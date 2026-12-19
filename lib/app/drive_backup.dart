import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backup/drive_backup_repository.dart';
import '../data/backup/drive_backup_service.dart';
import '../data/backup/drive_client.dart';
import '../data/io/backup_schedule.dart';
import '../domain/account/account.dart';
import '../domain/backup/drive_backup.dart';
import '../domain/reminders/reminder_planner.dart';
import 'account.dart';
import 'di.dart';

final driveAccessProvider = Provider<DriveAccess>(
  (ref) => const GoogleDriveAccess(),
);

final driveFilesProvider = Provider<DriveFiles>(
  (ref) => DriveClient(ref.watch(driveAccessProvider)),
);

final backupScheduleProvider = Provider<BackupSchedule>(
  (ref) => const SystemBackupSchedule(),
);

final driveBackupRepositoryProvider = Provider<DriveBackupRepository>(
  (ref) => DriveBackupRepository(ref.watch(secureStoreProvider)),
);

final driveBackupServiceProvider = Provider<DriveBackupService>(
  (ref) => DriveBackupService(
    ref.watch(backupServiceProvider),
    ref.watch(driveBackupRepositoryProvider),
    ref.watch(driveAccessProvider),
    ref.watch(driveFilesProvider),
    ref.watch(appPathsProvider),
    ref.watch(clockProvider),
  ),
);

/// Estado de las copias automáticas en Drive (D77).
final driveBackupProvider =
    AsyncNotifierProvider<DriveBackupController, DriveBackupState>(
      DriveBackupController.new,
    );

final class DriveBackupController extends AsyncNotifier<DriveBackupState> {
  DriveBackupService get _service => ref.read(driveBackupServiceProvider);
  BackupSchedule get _schedule => ref.read(backupScheduleProvider);
  DriveBackupRepository get _repo => ref.read(driveBackupRepositoryProvider);

  @override
  Future<DriveBackupState> build() =>
      ref.watch(driveBackupRepositoryProvider).load();

  /// Pide el permiso de Drive, primero con la cuenta con la que entró a la
  /// app, si la hay. La ventana de Google es del sistema: al volver no se
  /// pide el PIN.
  Future<String> authorize({String? email}) {
    final account = ref.read(accountProvider);
    return ref
        .read(externalActivityProvider)
        .run(
          () => _service.authorize(
            email:
                email ??
                (account.mode == AccountMode.google
                    ? account.user?.email
                    : null),
          ),
        );
  }

  Future<void> activate({
    required String email,
    required String password,
    DriveFrequency frequency = DriveFrequency.weekly,
    bool wifiOnly = true,
  }) async {
    state = AsyncData(
      await _service.activate(
        email: email,
        password: password,
        frequency: frequency,
        wifiOnly: wifiOnly,
      ),
    );
    await _schedule.schedule(frequency, wifiOnly: wifiOnly, replace: true);
  }

  Future<void> change({DriveFrequency? frequency, bool? wifiOnly}) async {
    final now = await _repo.load();
    final next = DriveBackupState(
      isEnabled: now.isEnabled,
      frequency: frequency ?? now.frequency,
      wifiOnly: wifiOnly ?? now.wifiOnly,
      email: now.email,
      lastSuccessAt: now.lastSuccessAt,
      failures: now.failures,
      lastProblem: now.lastProblem,
    );
    await _repo.save(next);
    state = AsyncData(next);
    await _schedule.schedule(
      next.frequency,
      wifiOnly: next.wifiOnly,
      replace: true,
    );
  }

  /// Hace una copia ya. Si se perdió el permiso, lo vuelve a pedir.
  Future<DriveProblem?> runNow() async {
    var problem = await _service.run();
    if (problem == DriveProblem.notAllowed) {
      await authorize(email: (await _repo.load()).email);
      problem = await _service.run();
    }
    await reload();
    return problem;
  }

  Future<bool> deactivate({required bool deleteCopies}) async {
    final revoked = await _service.deactivate(deleteCopies: deleteCopies);
    await _schedule.cancel();
    await reload();
    return revoked;
  }

  /// Vuelve a leerlo: pudo cambiar con la app cerrada.
  Future<void> reload() async {
    final next = await _repo.load();
    if (!ref.mounted) return;
    state = AsyncData(next);
    ref.invalidate(backupReminderDatesProvider);
  }

  /// Al abrir la app: confirma que sigue programada y, si el teléfono no la
  /// hizo a tiempo, la pide cuanto antes.
  Future<void> keepScheduled() async {
    await reload();
    final now = state.value;
    if (now == null || !now.isEnabled) return;
    await _schedule.schedule(now.frequency, wifiOnly: now.wifiOnly);
    if (DriveBackupRules.isOverdue(now, ref.read(clockProvider).now())) {
      await _schedule.catchUp(wifiOnly: now.wifiOnly);
    }
  }
}

/// El aviso del teléfono cuando las copias llevan varias fallas seguidas.
OneTimeAlert driveBackupAlert(DriveBackupState state) => OneTimeAlert(
  key: 'copia-drive',
  title: 'Tus copias en Google Drive no se están guardando',
  body: (state.lastProblem ?? DriveProblem.failed).message,
);

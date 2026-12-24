import 'package:flutter/foundation.dart';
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
import 'sheets_export.dart';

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
    bool includeAttachments = true,
  }) async {
    state = AsyncData(
      await _service.activate(
        email: email,
        password: password,
        frequency: frequency,
        wifiOnly: wifiOnly,
        includeAttachments: includeAttachments,
      ),
    );
    await _schedule.schedule(frequency, wifiOnly: wifiOnly, replace: true);
    await _realignSheets();
  }

  /// La hoja de Google Sheets se actualiza el mismo día que la próxima copia,
  /// en su propia tarea (D87). Si eso falla, las copias siguen igual.
  Future<void> _realignSheets() async {
    try {
      await ref
          .read(sheetsExportProvider.notifier)
          .realign(backupsJustScheduled: true);
    } on Object catch (e) {
      debugPrint('Hoja de Sheets: ${e.runtimeType}');
    }
  }

  Future<void> change({
    DriveFrequency? frequency,
    bool? wifiOnly,
    bool? includeAttachments,
  }) async {
    final now = await _repo.load();
    final next = now.copyWith(
      frequency: frequency,
      wifiOnly: wifiOnly,
      includeAttachments: includeAttachments,
      // Apagados, no falta ninguno.
      pendingAttachments: includeAttachments ?? true ? null : 0,
      attachmentsProblem: includeAttachments ?? true ? null : () => null,
    );
    await _repo.save(next);
    state = AsyncData(next);
    await _schedule.schedule(
      next.frequency,
      wifiOnly: next.wifiOnly,
      replace: true,
    );
    await _realignSheets();
  }

  /// Hace una copia ya. Si se perdió el permiso, lo vuelve a pedir.
  Future<DriveProblem?> runNow({AttachmentProgress? onProgress}) async {
    var problem = await _service.run(onProgress: onProgress);
    if (problem == DriveProblem.notAllowed) {
      await authorize(email: (await _repo.load()).email);
      problem = await _service.run(onProgress: onProgress);
    }
    await reload();
    return problem;
  }

  /// Si la hoja de Google Sheets sigue conectada, no quita el acceso de
  /// Google: lo comparten (D87).
  Future<bool> deactivate({required bool deleteCopies}) async {
    final sheets = await ref.read(sheetsExportRepositoryProvider).load();
    final revoked = await _service.deactivate(
      deleteCopies: deleteCopies,
      revoke: !sheets.isEnabled,
    );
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

/// Los comprobantes de una copia restaurada que faltan por bajar de Drive
/// (D84): cuántos, si se están bajando y por qué se detuvo.
typedef DriveRestoreState = ({int left, bool isRunning, String? problem});

final driveRestoreProvider =
    NotifierProvider<DriveRestoreController, DriveRestoreState>(
      DriveRestoreController.new,
    );

final class DriveRestoreController extends Notifier<DriveRestoreState> {
  DriveBackupService get _service => ref.read(driveBackupServiceProvider);

  @override
  DriveRestoreState build() => (left: 0, isRunning: false, problem: null);

  /// Baja los que falten, si los hay. Se llama al restaurar y al abrir la app:
  /// sigue donde iba. Devuelve el mensaje de cómo terminó, o `null`.
  /// [ask]: si se perdió el permiso, pedirlo.
  Future<String?> resume({bool ask = false}) async {
    if (state.isRunning) return null;
    state = (left: state.left, isRunning: true, problem: null);
    try {
      final left = await _service.pendingRestore();
      if (left == 0) {
        state = (left: 0, isRunning: false, problem: null);
        return null;
      }
      state = (left: left, isRunning: true, problem: null);
      int? lost;
      try {
        lost = await _service.downloadPending(onProgress: _progress);
      } on DriveException catch (e) {
        if (!ask || e.problem != DriveProblem.notAllowed) rethrow;
        await ref.read(driveBackupProvider.notifier).authorize();
        lost = await _service.downloadPending(onProgress: _progress);
      }
      if (!ref.mounted) return null;
      state = (left: 0, isRunning: false, problem: null);
      // Se restauró otra copia mientras tanto: ahora, los de esa.
      if (lost == null && await _service.pendingRestore() > 0) {
        return await resume();
      }
      // Los que se mostraron como faltantes ya están.
      ref.invalidate(thumbnailStoreProvider);
      return switch (lost) {
        null => null,
        0 => 'Tus comprobantes ya están en este teléfono.',
        1 => 'Comprobantes descargados. 1 no estaba en tu Google Drive.',
        final n =>
          'Comprobantes descargados. $n no estaban en tu Google Drive.',
      };
    } on Object catch (e) {
      var left = state.left;
      try {
        left = await _service.pendingRestore();
      } on Object {
        // Se queda con lo último que se supo.
      }
      if (!ref.mounted) return null;
      state = (
        left: left,
        isRunning: false,
        problem: e is DriveException
            ? e.message
            : 'No se pudieron descargar. Inténtalo otra vez.',
      );
      return null;
    }
  }

  void _progress(int done, int total) {
    if (ref.mounted) {
      state = (left: total - done + 1, isRunning: true, problem: null);
    }
  }

  /// La persona ya no los quiere: los movimientos quedan sin esos archivos.
  Future<void> cancel() async {
    await _service.cancelPendingRestore();
    state = (left: 0, isRunning: false, problem: null);
  }
}

/// El aviso del teléfono cuando las copias llevan varias fallas seguidas.
OneTimeAlert driveBackupAlert(DriveBackupState state) => OneTimeAlert(
  key: 'copia-drive',
  kind: ReminderKind.backup,
  // Donde se ve qué pasó y se vuelve a conectar Drive.
  target: const ReminderTarget(ReminderPlace.backups),
  title: 'Tus copias en Google Drive no se están guardando',
  body: (state.lastProblem ?? DriveProblem.failed).message,
);

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/backup/drive_client.dart';
import '../data/io/sheets_schedule.dart';
import '../data/sheets/sheets_client.dart';
import '../data/sheets/sheets_export_repository.dart';
import '../data/sheets/sheets_export_service.dart';
import '../domain/account/account.dart';
import '../domain/reminders/reminder_planner.dart';
import '../domain/sheets/sheets_export.dart';
import 'account.dart';
import 'di.dart';
import 'drive_backup.dart';

/// El permiso `drive.file`: solo los archivos que crea la app (D87).
final sheetsAccessProvider = Provider<DriveAccess>(
  (ref) => const GoogleDriveAccess(scope: SheetsExportRules.scope),
);

final sheetsFilesProvider = Provider<SheetsFiles>(
  (ref) => GoogleSheetsClient(ref.watch(sheetsAccessProvider)),
);

final sheetsScheduleProvider = Provider<SheetsSchedule>(
  (ref) => const SystemSheetsSchedule(),
);

final sheetsExportRepositoryProvider = Provider<SheetsExportRepository>(
  (ref) => SheetsExportRepository(ref.watch(secureStoreProvider)),
);

final sheetsExportServiceProvider = Provider<SheetsExportService>(
  (ref) => SheetsExportService(
    ref.watch(sheetsExportRepositoryProvider),
    ref.watch(sheetsAccessProvider),
    ref.watch(sheetsFilesProvider),
    ref.watch(ledgerRepositoryProvider),
    ref.watch(clockProvider),
  ),
);

/// Cómo terminó "Desconectar".
enum SheetsDisconnect {
  /// Se quitó el acceso de Hoymoni en la cuenta de Google.
  revoked,

  /// Las copias en Drive siguen usando el acceso: se dejó.
  shared,

  /// No se pudo quitar ahora (sin conexión): se puede hacer en la cuenta.
  notRevoked,
}

/// Estado de la exportación a Google Sheets (D87).
final sheetsExportProvider =
    AsyncNotifierProvider<SheetsExportController, SheetsExportState>(
      SheetsExportController.new,
    );

final class SheetsExportController extends AsyncNotifier<SheetsExportState> {
  SheetsExportService get _service => ref.read(sheetsExportServiceProvider);
  SheetsSchedule get _schedule => ref.read(sheetsScheduleProvider);
  SheetsExportRepository get _repo => ref.read(sheetsExportRepositoryProvider);

  @override
  Future<SheetsExportState> build() =>
      ref.watch(sheetsExportRepositoryProvider).load();

  /// Pide el permiso, primero con la cuenta de las copias o con la que entró
  /// a la app. La ventana de Google es del sistema: al volver no se pide el
  /// PIN.
  Future<String> _authorize({String? email}) async {
    final account = ref.read(accountProvider);
    final drive = await ref.read(driveBackupRepositoryProvider).load();
    return ref
        .read(externalActivityProvider)
        .run(
          () => _service.authorize(
            email:
                email ??
                drive.email ??
                (account.mode == AccountMode.google
                    ? account.user?.email
                    : null),
          ),
        );
  }

  /// Después de aceptar el aviso: permiso, carpeta, hoja y primera
  /// exportación. Devuelve el problema de la exportación, si lo hubo.
  Future<SheetsProblem?> enable() async {
    final email = await _authorize();
    final problem = await _service.enable(email: email);
    await reload();
    await _reschedule();
    return problem;
  }

  /// "Exportar ahora". Si se perdió el permiso, lo vuelve a pedir una vez.
  Future<SheetsProblem?> exportNow() async {
    var problem = await _service.run();
    if (problem == SheetsProblem.notAllowed) {
      await _authorize(email: (await _repo.load()).email);
      problem = await _service.run();
    }
    await reload();
    return problem;
  }

  /// La hoja ya no estaba: una nueva.
  Future<SheetsProblem?> recreate() async {
    final problem = await _service.recreate();
    await reload();
    return problem;
  }

  Future<void> setWeekly({required bool weekly}) async {
    state = AsyncData(await _service.setWeekly(weekly: weekly));
    if (weekly) {
      await _reschedule();
    } else {
      await _schedule.cancel();
    }
  }

  /// Olvida la hoja (que se queda en el Drive) y deja de exportar. Solo
  /// quita el acceso de Google si las copias en Drive no lo usan.
  Future<SheetsDisconnect> disconnect() async {
    final backups = await ref.read(driveBackupRepositoryProvider).load();
    final revoked = await _service.disconnect(revoke: !backups.isEnabled);
    await _schedule.cancel();
    await reload();
    return backups.isEnabled
        ? SheetsDisconnect.shared
        : revoked
        ? SheetsDisconnect.revoked
        : SheetsDisconnect.notRevoked;
  }

  /// Las copias en Drive cambiaron de horario: la exportación semanal pasa al
  /// día de la próxima copia, con el mismo ritmo. No las encadena.
  Future<void> realign({bool backupsJustScheduled = false}) async {
    final now = await _repo.load();
    if (!now.isEnabled || !now.weekly) return;
    await _reschedule(backupsJustScheduled: backupsJustScheduled);
  }

  Future<void> _reschedule({
    bool replace = true,
    bool backupsJustScheduled = false,
  }) async {
    final sheets = await _repo.load();
    if (!sheets.isEnabled || !sheets.weekly) return;
    final backups = await ref.read(driveBackupRepositoryProvider).load();
    await _schedule.schedule(
      firstDelay: SheetsExportRules.firstDelay(
        backups: backups,
        sheets: sheets,
        now: ref.read(clockProvider).now(),
        backupsJustScheduled: backupsJustScheduled,
      ),
      wifiOnly: !backups.isEnabled || backups.wifiOnly,
      replace: replace,
    );
  }

  /// Vuelve a leerlo: pudo cambiar con la app cerrada.
  Future<void> reload() async {
    final next = await _repo.load();
    if (!ref.mounted) return;
    state = AsyncData(next);
  }

  /// Al abrir la app: confirma que sigue programada y, si el teléfono no la
  /// hizo a tiempo, la pide cuanto antes.
  Future<void> keepScheduled() async {
    await reload();
    final now = state.value;
    if (now == null || !now.isEnabled || !now.weekly) return;
    await _reschedule(replace: false);
    if (SheetsExportRules.isOverdue(now, ref.read(clockProvider).now())) {
      final backups = await ref.read(driveBackupRepositoryProvider).load();
      await _schedule.catchUp(wifiOnly: !backups.isEnabled || backups.wifiOnly);
    }
  }
}

/// El aviso del teléfono cuando la hoja necesita a la persona o lleva varias
/// fallas seguidas.
OneTimeAlert sheetsExportAlert(SheetsExportState state) => OneTimeAlert(
  key: 'hoja-sheets',
  kind: ReminderKind.sheets,
  // Donde se elige otra hoja o se vuelve a conectar.
  target: const ReminderTarget(ReminderPlace.sheets),
  title: 'Tu hoja de Google Sheets no se está actualizando',
  body: (state.lastProblem ?? SheetsProblem.failed).message,
);

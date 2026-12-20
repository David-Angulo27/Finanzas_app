import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/backup/drive_backup.dart';
import 'background_capture.dart';
import 'di.dart';
import 'drive_backup.dart';

/// La copia automática en Drive con la app cerrada (D77). Android arranca
/// esto sin pantalla (`DriveBackupWorker.kt`) y lo apaga al terminar.
Future<void> runBackgroundBackup() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final container = ProviderContainer();
  var retry = false;
  try {
    retry = await backUpInBackground(container);
  } on Object catch (e) {
    // Solo el tipo: el mensaje del error podría traer datos.
    debugPrint('No se pudo hacer la copia: ${e.runtimeType}');
  } finally {
    final schedule = container.read(backupScheduleProvider);
    container.dispose();
    await schedule.finished(retry: retry);
  }
}

/// Devuelve si vale la pena intentarlo más tarde.
Future<bool> backUpInBackground(ProviderContainer container) async {
  // Crear o actualizar la base es de la app.
  final file = await container.read(appPathsProvider).databaseFile();
  if (!await isDatabaseReady(file)) return false;
  final problem = await container
      .read(driveBackupServiceProvider)
      .run(inBackground: true);
  if (problem != null) await _warn(container);
  // Los comprobantes que no alcanzaron a subir siguen en el reintento.
  final pending = (await container.read(driveBackupRepositoryProvider).load())
      .pendingAttachments;
  await container.read(databaseProvider).close();
  return problem?.isTemporary ?? pending > 0;
}

/// Avisa una vez cuando ya hace falta que la persona lo mire.
Future<void> _warn(ProviderContainer container) async {
  try {
    final state = await container.read(driveBackupRepositoryProvider).load();
    if (!state.needsAttention) return;
    // Solo al llegar al límite: no repetirlo en cada intento.
    if (state.failures > 1 &&
        state.failures != DriveBackupRules.failuresToWarn) {
      return;
    }
    final profile = await container.read(profileRepositoryProvider).get();
    final scheduler = container.read(notificationSchedulerProvider);
    if (!profile.notificationsEnabled || !await scheduler.isAllowed()) return;
    await scheduler.showNow(driveBackupAlert(state));
  } on Object catch (e) {
    debugPrint('Aviso de copia: ${e.runtimeType}');
  }
}

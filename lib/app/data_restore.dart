import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backup/backup_restorer.dart';
import '../data/backup/drive_backup_service.dart';
import '../data/database/app_database.dart';
import '../shared/widgets/dialogs.dart';
import 'di.dart';
import 'drive_backup.dart';

/// Mensaje para mostrar una sola vez al volver a la app (por ejemplo, tras
/// restaurar, cuando la pantalla que lo pidió ya no existe).
final appNoticeProvider = NotifierProvider<AppNotice, String?>(AppNotice.new);

final class AppNotice extends Notifier<String?> {
  @override
  String? build() => null;

  void show(String message) => state = message;

  /// Devuelve el mensaje pendiente y lo borra.
  String? take() {
    final message = state;
    state = null;
    return message;
  }
}

/// Restaura una copia ya revisada (D45):
/// 1. guarda una copia automática de los datos actuales (para deshacer);
/// 2. suspende la base de datos: la app queda en "Restaurando", se descartan
///    las consultas en vivo y se cierra;
/// 3. reemplaza la base de datos y los comprobantes (si algo falla, quedan
///    como estaban);
/// 4. la reanuda: se vuelve a abrir y todo se reconstruye;
/// 5. rehace las miniaturas y, si la copia es de Google Drive (cuenta
///    [driveEmail]), empieza a bajar los comprobantes que falten (D84).
///
/// Usa el contenedor de providers (no un `WidgetRef`): la pantalla que lo
/// pide deja de existir durante el proceso.
Future<void> restoreBackup(
  ProviderContainer container,
  BackupInspection inspection, {
  String? driveEmail,
}) async {
  await container.read(backupServiceProvider).createSafetyCopy();
  final db = container.read(databaseProvider);
  final restorer = container.read(backupRestorerProvider);
  // Antes de suspender la base de datos: después ya no se puede pedir.
  final drive = container.read(driveBackupServiceProvider);
  final suspension = container.read(databaseSuspendedProvider.notifier)
    ..set(suspended: true, message: 'Restaurando tus datos…');
  await WidgetsBinding.instance.endOfFrame;
  var restored = false;
  try {
    await closeQuietly(db);
    await restorer.replaceData(inspection);
    restored = true;
    final downloads = await _keepDownloads(drive, inspection, driveEmail);
    container
        .read(appNoticeProvider.notifier)
        .show(
          'Datos restaurados. Tus datos anteriores quedaron en una copia '
          'automática, por si necesitas deshacerlo.'
          '$downloads',
        );
  } on Object catch (e) {
    container
        .read(appNoticeProvider.notifier)
        .show(
          'No se pudo restaurar: ${errorMessage(e)} Tus datos no cambiaron.',
        );
  } finally {
    suspension.set(suspended: false);
  }
  if (restored) unawaited(_finishAttachments(container));
}

/// Anota los comprobantes por bajar. Los datos ya están restaurados: si esto
/// falla, se dice, pero no cambia lo demás. Devuelve qué contarle a la persona.
Future<String> _keepDownloads(
  DriveBackupService drive,
  BackupInspection inspection,
  String? email,
) async {
  final entries = inspection.inDrive;
  try {
    if (entries.isEmpty) {
      await drive.cancelPendingRestore();
      return '';
    }
    await drive.keepPendingRestore(email, entries, inspection.key!);
    return ' Tus comprobantes se están descargando de Google Drive: puedes '
        'seguir usando la app.';
  } on Object {
    return entries.isEmpty
        ? ''
        : ' No se pudieron descargar los comprobantes: restaura la copia otra '
              'vez para tenerlos.';
  }
}

Future<void> _finishAttachments(ProviderContainer container) async {
  try {
    final all = await container
        .read(attachmentRepositoryProvider)
        .watchAll()
        .first;
    await container.read(thumbnailStoreProvider).rebuild([
      for (final s in all) s.attachment,
    ]);
  } on Object catch (e) {
    // Se hacen solas al mostrarlas.
    debugPrint('Miniaturas: ${e.runtimeType}');
  }
  await container.read(driveRestoreProvider.notifier).resume();
}

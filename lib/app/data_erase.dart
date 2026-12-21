import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/database/app_database.dart';
import '../data/erase/local_data_eraser.dart';
import '../domain/account/account.dart';
import 'account.dart';
import 'app_lock.dart';
import 'di.dart';
import 'drive_backup.dart';
import 'privacy.dart';
import 'sheets_export.dart';

/// Borra todos los datos de Hoymoni en este teléfono y, si [deleteAccount],
/// también la cuenta de Google en Firebase (D60). Al terminar la app queda
/// como recién instalada: bienvenida y recorrido inicial.
///
/// Orden:
/// 0. Apaga las copias automáticas en Drive y quita el acceso (D77). Con
///    [deleteDriveCopies], antes borra esas copias: si falla, lanza el error y
///    **no se borra nada**. Desconecta la hoja de Google Sheets, que se queda
///    en el Drive (D87).
/// 1. Si se elimina la cuenta, sigue eso (necesita internet). Si falla,
///    lanza [AuthException] y **no se borra nada**.
///    Si no, solo se cierra la sesión de Google (la cuenta se conserva).
/// 2. Cancela los recordatorios programados.
/// 3. Suspende y cierra la base de datos; borra la base, los comprobantes y
///    las copias guardadas dentro de la app.
/// 4. Borra el almacenamiento seguro (PIN, huella, forma de entrar, fechas
///    de copia).
/// 5. Reanuda: se crea una base nueva y se vuelve a leer todo.
///
/// Usa el contenedor de providers (no un `WidgetRef`): la pantalla que lo
/// pide deja de existir durante el proceso.
Future<void> eraseAllData(
  ProviderContainer container, {
  required bool deleteAccount,
  bool deleteDriveCopies = false,
}) async {
  if ((await container.read(driveBackupRepositoryProvider).load()).isEnabled) {
    await container
        .read(driveBackupProvider.notifier)
        .deactivate(deleteCopies: deleteDriveCopies);
  }
  // La hoja de Google Sheets se queda en el Drive; se deja de usar y se quita
  // el acceso (D87).
  if ((await container.read(sheetsExportRepositoryProvider).load()).isEnabled) {
    await container.read(sheetsExportProvider.notifier).disconnect();
  }
  final auth = container.read(authServiceProvider);
  final external = container.read(externalActivityProvider);
  if (deleteAccount) {
    // La ventana de Google es del sistema: al volver no se pide el PIN.
    await external.run(auth.deleteAccount);
  } else if (container.read(accountProvider).mode == AccountMode.google) {
    try {
      await auth.signOut();
    } on Object {
      // Sin conexión no importa: la sesión local se borra en el paso 4.
    }
  }

  try {
    await container.read(notificationSchedulerProvider).cancelScheduled();
    await container.read(captureBridgeProvider).keepNotices(const {});
  } on Object {
    // Sin permiso de notificaciones no hay nada programado.
  }

  final db = container.read(databaseProvider);
  final suspension = container.read(databaseSuspendedProvider.notifier)
    ..set(suspended: true, message: 'Borrando tus datos…');
  await WidgetsBinding.instance.endOfFrame;
  try {
    await closeQuietly(db);
    await LocalDataEraser(container.read(appPathsProvider)).eraseFiles();
    await container.read(secureStoreProvider).deleteAll();
  } finally {
    suspension.set(suspended: false);
    // Lo que vive fuera de la base: forma de entrar, bloqueo y copias.
    container
      ..invalidate(accountProvider)
      ..invalidate(appLockProvider)
      ..invalidate(privacyProvider)
      ..invalidate(privacyTickProvider)
      ..invalidate(driveBackupProvider)
      ..invalidate(sheetsExportProvider)
      ..invalidate(backupReminderDatesProvider);
  }
}

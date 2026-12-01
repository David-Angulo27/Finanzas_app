import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../data/backup/backup_restorer.dart';
import '../data/database/app_database.dart';
import '../shared/widgets/dialogs.dart';
import 'di.dart';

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
/// 4. la reanuda: se vuelve a abrir y todo se reconstruye.
///
/// Usa el contenedor de providers (no un `WidgetRef`): la pantalla que lo
/// pide deja de existir durante el proceso.
Future<void> restoreBackup(
  ProviderContainer container,
  BackupInspection inspection,
) async {
  await container.read(backupServiceProvider).createSafetyCopy();
  final db = container.read(databaseProvider);
  final restorer = container.read(backupRestorerProvider);
  final suspension = container.read(databaseSuspendedProvider.notifier)
    ..set(suspended: true, message: 'Restaurando tus datos…');
  await WidgetsBinding.instance.endOfFrame;
  try {
    await closeQuietly(db);
    await restorer.replaceData(inspection);
    container
        .read(appNoticeProvider.notifier)
        .show(
          'Datos restaurados. Tus datos anteriores quedaron en una copia '
          'automática, por si necesitas deshacerlo.',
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
}

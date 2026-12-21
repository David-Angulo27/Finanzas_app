import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/sheets/sheets_export.dart';
import 'background_capture.dart';
import 'di.dart';
import 'sheets_export.dart';

/// La exportación semanal a Google Sheets con la app cerrada (D87). Android
/// arranca esto sin pantalla (`SheetsExportWorker.kt`) y lo apaga al
/// terminar. No depende de las copias en Drive ni las toca.
Future<void> runBackgroundSheets() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final container = ProviderContainer();
  var retry = false;
  try {
    retry = await exportSheetsInBackground(container);
  } on Object catch (e) {
    // Solo el tipo: el mensaje del error podría traer datos.
    debugPrint('No se pudo actualizar la hoja: ${e.runtimeType}');
  } finally {
    final schedule = container.read(sheetsScheduleProvider);
    container.dispose();
    await schedule.finished(retry: retry);
  }
}

/// Devuelve si vale la pena intentarlo más tarde.
Future<bool> exportSheetsInBackground(ProviderContainer container) async {
  final file = await container.read(appPathsProvider).databaseFile();
  if (!await isDatabaseReady(file)) return false;
  final state = await container.read(sheetsExportRepositoryProvider).load();
  if (!state.isEnabled || !state.weekly) {
    await container.read(databaseProvider).close();
    return false;
  }
  final problem = await container
      .read(sheetsExportServiceProvider)
      .run(inBackground: true);
  if (problem != null) await _warn(container);
  await container.read(databaseProvider).close();
  return problem?.isTemporary ?? false;
}

/// Avisa una vez cuando ya hace falta que la persona lo mire.
Future<void> _warn(ProviderContainer container) async {
  try {
    final state = await container.read(sheetsExportRepositoryProvider).load();
    if (!state.needsAttention) return;
    if (state.failures > 1 &&
        state.failures != SheetsExportRules.failuresToWarn) {
      return;
    }
    final profile = await container.read(profileRepositoryProvider).get();
    final scheduler = container.read(notificationSchedulerProvider);
    if (!profile.notificationsEnabled || !await scheduler.isAllowed()) return;
    await scheduler.showNow(sheetsExportAlert(state));
  } on Object catch (e) {
    debugPrint('Aviso de la hoja: ${e.runtimeType}');
  }
}

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/database/app_database.dart';
import '../features/capture/capture_notifier.dart';
import '../features/capture/capture_providers.dart';
import '../features/today_widget/today_widget_sync.dart';
import 'di.dart';

/// Lee los mensajes que llegan con la app cerrada (D66). Android arranca esto
/// sin pantalla, y lo apaga al terminar.
Future<void> runBackgroundCapture() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  final container = ProviderContainer();
  final bridge = container.read(captureBridgeProvider);
  try {
    final file = await container.read(appPathsProvider).databaseFile();
    if (await isDatabaseReady(file)) {
      await container.read(captureIntakeProvider).receiveFrom(bridge);
      await container.read(captureNotifierProvider).confirmTapped();
      await _refreshWidget(container);
      await container.read(databaseProvider).close();
    }
  } on Object catch (e) {
    // Solo el tipo: el mensaje del error podría traer datos.
    debugPrint('No se pudo leer lo capturado: ${e.runtimeType}');
  } finally {
    // Lo que no se pudo atender se pierde: si quedara pendiente, Android
    // arrancaría esto otra vez, sin parar.
    await bridge.take();
    await bridge.takeConfirmations();
    container.dispose();
    await bridge.finished();
  }
}

/// El widget es un complemento: si falla, la base se cierra igual.
Future<void> _refreshWidget(ProviderContainer container) async {
  try {
    await refreshTodayWidget(container);
  } on Object catch (e) {
    debugPrint('Widget: ${e.runtimeType}');
  }
}

/// Con la app cerrada no se crea ni se actualiza la base de datos: eso es de
/// la app. La versión está en el encabezado del archivo (bytes 60 a 63).
Future<bool> isDatabaseReady(File file) async {
  if (!file.existsSync()) return false;
  final reader = await file.open();
  try {
    await reader.setPosition(60);
    final bytes = await reader.read(4);
    return bytes.length == 4 &&
        ByteData.sublistView(bytes).getUint32(0) ==
            AppDatabase.currentSchemaVersion;
  } finally {
    await reader.close();
  }
}

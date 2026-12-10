import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/background_capture.dart';

void main() {
  runApp(const ProviderScope(child: FinanzasApp()));
}

/// Lo arranca Android, sin pantalla, cuando llega un mensaje con la app
/// cerrada (D66, `CaptureHub.kt`).
@pragma('vm:entry-point')
Future<void> captureMain() => runBackgroundCapture();

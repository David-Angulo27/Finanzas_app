import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'app/background_backup.dart';
import 'app/background_capture.dart';
import 'app/background_sheets.dart';
import 'app/theme/app_typography.dart';

void main() {
  AppTypography.registerLicense();
  runApp(const ProviderScope(child: FinanzasApp()));
}

/// Lo arranca Android, sin pantalla, cuando llega un mensaje con la app
/// cerrada (D66, `CaptureHub.kt`).
@pragma('vm:entry-point')
Future<void> captureMain() => runBackgroundCapture();

/// Lo arranca Android, sin pantalla, cuando toca la copia automática en Drive
/// (D77, `DriveBackupWorker.kt`).
@pragma('vm:entry-point')
Future<void> backupMain() => runBackgroundBackup();

/// Lo arranca Android, sin pantalla, cuando toca actualizar la hoja de Google
/// Sheets (D87, `SheetsExportWorker.kt`). Es aparte de las copias.
@pragma('vm:entry-point')
Future<void> sheetsMain() => runBackgroundSheets();

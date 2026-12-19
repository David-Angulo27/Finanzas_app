import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../io/attachment_picker.dart';

/// Dónde viven los datos de la app. Las pruebas usan carpetas temporales.
final class AppPaths {
  const AppPaths({
    required this.databaseFile,
    required this.attachmentsDirectory,
    required this.workDirectory,
    required this.exportDirectory,
    this.cacheDirectory,
  });

  /// Rutas reales del teléfono. La base de datos sigue en el mismo lugar que
  /// usaba `drift_flutter` desde la Fase 1.
  static const device = AppPaths(
    databaseFile: _deviceDatabaseFile,
    attachmentsDirectory: defaultAttachmentDirectory,
    workDirectory: _deviceWorkDirectory,
    exportDirectory: _deviceExportDirectory,
    cacheDirectory: getTemporaryDirectory,
  );

  final Future<File> Function() databaseFile;
  final Future<Directory> Function() attachmentsDirectory;

  /// Carpeta privada para preparar, revisar y guardar copias (incluidas las
  /// automáticas antes de restaurar). Excluida del respaldo de Android.
  final Future<Directory> Function() workDirectory;

  /// Carpeta temporal donde se deja la copia creada para guardarla fuera
  /// (el sistema la limpia; no queda una copia en un lugar público). En
  /// Android, el `FileProvider` solo comparte esta carpeta.
  final Future<Directory> Function() exportDirectory;

  /// Archivos temporales: lo exportado para compartir, fotos de la cámara.
  final Future<Directory> Function()? cacheDirectory;
}

Future<File> _deviceDatabaseFile() async {
  if (Platform.isIOS) {
    // En su propia carpeta, que AppDelegate.swift saca de la copia de iCloud
    // (D76). Todavía no hay iPhone con la app: no hay nada que mover.
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'datos'));
    await dir.create(recursive: true);
    return File(p.join(dir.path, 'finanzas.sqlite'));
  }
  return File(
    p.join((await getApplicationDocumentsDirectory()).path, 'finanzas.sqlite'),
  );
}

Future<Directory> _deviceWorkDirectory() async => Directory(
  p.join((await getApplicationSupportDirectory()).path, 'respaldos'),
);

Future<Directory> _deviceExportDirectory() async => Directory(
  p.join((await getTemporaryDirectory()).path, 'respaldo-saliente'),
);

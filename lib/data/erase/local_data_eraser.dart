import 'dart:io';

import '../backup/app_paths.dart';

/// Borra del teléfono todos los archivos de datos de Hoymoni (D60): la base
/// de datos, los comprobantes, las copias automáticas y las copias que se
/// dejaron para guardar fuera. La base de datos debe estar cerrada.
///
/// No toca nada fuera de la app: las copias que la persona guardó en Drive o
/// en otra carpeta siguen siendo suyas.
final class LocalDataEraser {
  const LocalDataEraser(this._paths);

  final AppPaths _paths;

  Future<void> eraseFiles() async {
    final db = await _paths.databaseFile();
    // La base y sus archivos auxiliares, y los restos de una restauración
    // interrumpida (ver BackupRestorer.replaceData).
    for (final suffix in [
      '',
      '-wal',
      '-shm',
      '-journal',
      '.anterior',
      '.nueva',
    ]) {
      final file = File('${db.path}$suffix');
      if (file.existsSync()) await file.delete();
    }
    final attachments = await _paths.attachmentsDirectory();
    for (final dir in [
      attachments,
      Directory('${attachments.path}.anterior'),
      await _paths.workDirectory(),
      await _paths.exportDirectory(),
    ]) {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
    final cache = await _paths.cacheDirectory?.call();
    if (cache == null || !cache.existsSync()) return;
    for (final item in cache.listSync()) {
      try {
        await item.delete(recursive: true);
      } on FileSystemException {
        // En uso por el sistema: Android lo limpia solo.
      }
    }
  }
}

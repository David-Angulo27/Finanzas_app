import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/clock.dart';
import '../database/app_database.dart';

/// Copia de seguridad básica (Fase 2): una copia exacta y consistente del
/// archivo SQLite, lista para guardarse fuera del teléfono.
///
/// Se usa `VACUUM INTO`, que SQLite garantiza consistente aunque la base de
/// datos esté en uso. La restauración validada llegará en la Fase 9; mientras
/// tanto, este archivo conserva todos los datos y relaciones.
final class BackupService {
  const BackupService(this._db, this._clock);

  final AppDatabase _db;
  final Clock _clock;

  /// Crea el archivo de copia en [directory] y lo devuelve.
  Future<File> createBackup(Directory directory) async {
    final now = _clock.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final stamp =
        '${now.year}${two(now.month)}${two(now.day)}-'
        '${two(now.hour)}${two(now.minute)}${two(now.second)}';
    final file = File(
      p.join(directory.path, 'finanzas-respaldo-$stamp.sqlite'),
    );
    if (file.existsSync()) await file.delete();
    await _db.customStatement('VACUUM INTO ?', [file.path]);
    return file;
  }
}

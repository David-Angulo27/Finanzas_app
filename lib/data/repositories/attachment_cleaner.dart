import 'dart:io';

import 'package:path/path.dart' as p;

import '../database/app_database.dart';
import '../io/thumbnail_store.dart';
import 'drift_attachment_repository.dart';

/// Borra los archivos que ya no son de ningún movimiento (D84) y lo temporal
/// que se quedó: fotos de la cámara a medias, archivos elegidos y no usados,
/// copias para compartir y miniaturas sobrantes.
///
/// Solo toca lo que lleva más de [_grace] sin cambios: un comprobante se copia
/// un instante antes de anotarse en la base de datos.
final class AttachmentCleaner {
  const AttachmentCleaner(
    this._db,
    this._attachments,
    this._cache,
    this._thumbnails,
  );

  final AppDatabase _db;
  final AttachmentDirectory _attachments;
  final Future<Directory> Function() _cache;
  final ThumbnailStore _thumbnails;

  static const _grace = Duration(hours: 24);

  /// Carpetas de la caché con archivos de paso.
  static const temporary = ['camera', 'comprobantes-nuevos', 'compartir'];

  /// Cuántos comprobantes sin dueño borró.
  Future<int> run(DateTime now) async {
    final rows = await _db.select(_db.attachmentTable).get();
    final limit = now.subtract(_grace);
    final names = {for (final r in rows) r.fileName};
    final count = _clean(
      await _attachments(),
      limit,
      keep: (name) => names.contains(name),
    );
    final cache = await _cache();
    for (final folder in temporary) {
      _clean(Directory(p.join(cache.path, folder)), limit);
    }
    final ids = {for (final r in rows) '${r.id}.jpg'};
    _clean(await _thumbnails.folder(), limit, keep: ids.contains);
    return count;
  }

  static int _clean(
    Directory dir,
    DateTime limit, {
    bool Function(String name)? keep,
  }) {
    if (!dir.existsSync()) return 0;
    var count = 0;
    for (final file in dir.listSync()) {
      if (file is! File || (keep?.call(p.basename(file.path)) ?? false)) {
        continue;
      }
      try {
        if (file.lastModifiedSync().isAfter(limit)) continue;
        file.deleteSync();
        count++;
      } on FileSystemException {
        // En uso, o ya no está: será la próxima vez.
      }
    }
    return count;
  }
}

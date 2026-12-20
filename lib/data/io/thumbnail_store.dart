import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../../domain/attachments/attachment.dart';
import 'attachment_tools.dart';

/// Miniaturas de los comprobantes (D84), para que las listas no abran las
/// fotos completas. Viven en la caché: no van en las copias, el teléfono puede
/// borrarlas y se rehacen solas cuando faltan.
final class ThumbnailStore {
  ThumbnailStore(this._tools, this._cache, this._attachments);

  final AttachmentTools _tools;
  final Future<Directory> Function() _cache;
  final Future<Directory> Function() _attachments;

  static const folderName = 'miniaturas';

  final _working = <String, Future<File?>>{};
  final _failed = <String>{};

  /// De a una: al desplazarse rápido no se juntan cientos.
  Future<void> _queue = Future.value();

  Future<Directory> folder() async =>
      Directory(p.join((await _cache()).path, folderName));

  /// La miniatura de [a], que se crea si falta. `null` si ese archivo no tiene
  /// (un ZIP) o no está en el teléfono.
  Future<File?> of(Attachment a) async {
    if (!a.kind.hasThumbnail || _failed.contains(a.id)) return null;
    final file = File(p.join((await folder()).path, '${a.id}.jpg'));
    if (file.existsSync()) return file;
    return _working[a.id] ??= _make(
      a,
      file,
    ).whenComplete(() => unawaited(_working.remove(a.id)));
  }

  Future<File?> _make(Attachment a, File target) {
    final done = Completer<File?>();
    _queue = _queue.then((_) async {
      // A medias (se cerró la app) no debe pasar por una miniatura.
      final part = File('${target.path}.parte');
      try {
        final source = File(p.join((await _attachments()).path, a.fileName));
        // Todavía no llega (se baja de Drive): se intenta otra vez al verla.
        if (!source.existsSync()) {
          done.complete(null);
          return;
        }
        final made = await _tools.thumbnail(
          source.path,
          part.path,
          isPdf: a.kind == AttachmentKind.pdf,
        );
        if (made) {
          await part.rename(target.path);
        } else {
          _failed.add(a.id);
        }
        done.complete(made ? target : null);
      } on Object {
        _failed.add(a.id);
        done.complete(null);
      } finally {
        if (part.existsSync()) part.deleteSync();
      }
    });
    return done.future;
  }

  Future<void> remove(Iterable<String> ids) async {
    final dir = await folder();
    for (final id in ids) {
      _failed.remove(id);
      final file = File(p.join(dir.path, '$id.jpg'));
      if (file.existsSync()) await file.delete();
    }
  }

  /// Borra las que haya y hace las de [all] otra vez (tras restaurar).
  Future<void> rebuild(Iterable<Attachment> all) async {
    _failed.clear();
    final dir = await folder();
    if (dir.existsSync()) await dir.delete(recursive: true);
    for (final a in all) {
      await of(a);
    }
  }
}

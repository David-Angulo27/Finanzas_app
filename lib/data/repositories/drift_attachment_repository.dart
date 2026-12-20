import 'dart:async';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/ids.dart';
import '../../domain/attachments/attachment.dart';
import '../../domain/attachments/attachment_storage.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';
import '../io/thumbnail_store.dart';

/// Carpeta privada donde se guardan los archivos de los comprobantes.
typedef AttachmentDirectory = Future<Directory> Function();

/// Comprobantes: la fila va en la base de datos y el archivo en una carpeta
/// privada de la app (no visible para otras apps ni para la galería).
final class DriftAttachmentRepository implements AttachmentRepository {
  const DriftAttachmentRepository(this._db, this._directory, {this.thumbnails});

  final AppDatabase _db;
  final AttachmentDirectory _directory;
  final ThumbnailStore? thumbnails;

  @override
  Stream<List<Attachment>> watch(String transactionId) =>
      (_db.select(_db.attachmentTable)
            ..where((a) => a.transactionId.equals(transactionId))
            ..orderBy([
              (a) => OrderingTerm.asc(a.createdAt),
              (a) => OrderingTerm.asc(a.rowId),
            ]))
          .watch()
          .map((rows) => [for (final r in rows) _toDomain(r)]);

  @override
  Stream<List<StoredAttachment>> watchAll() {
    final a = _db.attachmentTable;
    final t = _db.transactionTable;
    final c = _db.categoryTable;
    return _db
        .select(a)
        .join([
          innerJoin(t, t.id.equalsExp(a.transactionId)),
          leftOuterJoin(c, c.id.equalsExp(t.categoryId)),
        ])
        .watch()
        .map(
          (rows) => [
            for (final row in rows)
              _stored(
                row.readTable(a),
                row.readTable(t),
                row.readTableOrNull(c),
              ),
          ],
        );
  }

  static StoredAttachment _stored(
    AttachmentRow a,
    TransactionRow t,
    CategoryRow? c,
  ) => StoredAttachment(
    attachment: _toDomain(a),
    date: t.date,
    title: t.description ?? c?.name ?? t.type.label,
    emoji: c?.emoji,
    deletedAt: t.deletedAt,
  );

  static Attachment _toDomain(AttachmentRow r) => Attachment(
    id: r.id,
    transactionId: r.transactionId,
    fileName: r.fileName,
    originalName: r.originalName,
    mimeType: r.mimeType,
    sizeBytes: r.sizeBytes,
    createdAt: r.createdAt,
  );

  @override
  Future<String> add(String transactionId, AttachmentFile file) =>
      _writing([file], (copied) => _insert(transactionId, file, copied));

  @override
  Future<T> recordWith<T>(
    List<AttachmentFile> files,
    Future<T> Function() record, {
    required FutureOr<String?> Function(T result) movementOf,
  }) => files.isEmpty
      ? record()
      : _writing(files, (copied) async {
          final result = await record();
          final id = await movementOf(result);
          if (id != null) {
            for (final file in files) {
              await _insert(id, file, copied);
            }
          }
          return result;
        });

  /// Hace [action] todo o nada: si falla no queda ningún archivo sin fila, y
  /// los temporales siguen ahí para intentarlo otra vez.
  Future<T> _writing<T>(
    List<AttachmentFile> files,
    Future<T> Function(List<File> copied) action,
  ) async {
    final copied = <File>[];
    final T result;
    try {
      result = await _db.transaction(() => action(copied));
    } on Object {
      await _deleteFiles(copied);
      rethrow;
    }
    await _deleteFiles([for (final f in files) File(f.path)]);
    return result;
  }

  Future<String> _insert(
    String transactionId,
    AttachmentFile picked,
    List<File> copied,
  ) async {
    final tx = await (_db.select(
      _db.transactionTable,
    )..where((t) => t.id.equals(transactionId))).getSingleOrNull();
    if (tx == null || tx.deletedAt != null) {
      throw const DomainException('El movimiento no existe.');
    }
    final file = AttachmentRules.checked(picked);
    final dir = await _directory();
    final existing = await (_db.select(
      _db.attachmentTable,
    )..where((a) => a.transactionId.equals(transactionId))).get();
    if (existing.length >= AttachmentRules.maxPerTransaction) {
      throw AttachmentRules.tooMany;
    }
    for (final a in existing) {
      if (a.sizeBytes == file.sizeBytes &&
          await sameContent(
            File(file.path),
            File(p.join(dir.path, a.fileName)),
          )) {
        throw AttachmentRules.repeated(file.name);
      }
    }
    final id = newId();
    final fileName = '$id${AttachmentRules.extensionFor(file.mimeType)}';
    await dir.create(recursive: true);
    final target = File(p.join(dir.path, fileName));
    copied.add(target);
    await File(file.path).copy(target.path);
    await _db
        .into(_db.attachmentTable)
        .insert(
          AttachmentTableCompanion.insert(
            id: id,
            transactionId: transactionId,
            fileName: fileName,
            originalName: file.name,
            mimeType: file.mimeType,
            // Lo que de verdad quedó en el teléfono.
            sizeBytes: await target.length(),
          ),
        );
    return id;
  }

  @override
  Future<String?> firstMovementOf(String accountId) async {
    final row = await _db
        .customSelect(
          'SELECT t.id FROM transactions t '
          'JOIN entries e ON e.transaction_id = t.id '
          'WHERE e.account_id = ? AND t.deleted_at IS NULL '
          'ORDER BY t.created_at LIMIT 1',
          variables: [Variable.withString(accountId)],
        )
        .getSingleOrNull();
    return row?.read<String>('id');
  }

  @override
  Future<void> delete(Iterable<String> attachmentIds) async {
    final ids = attachmentIds.toSet();
    final rows = await (_db.select(
      _db.attachmentTable,
    )..where((a) => a.id.isIn(ids))).get();
    if (rows.isEmpty) return;
    await (_db.delete(_db.attachmentTable)..where((a) => a.id.isIn(ids))).go();
    final dir = await _directory();
    await _deleteFiles([
      for (final r in rows) File(p.join(dir.path, r.fileName)),
    ]);
    await thumbnails?.remove(ids);
  }

  @override
  Future<String> pathOf(Attachment attachment) async =>
      p.join((await _directory()).path, attachment.fileName);

  static Future<void> _deleteFiles(Iterable<File> files) async {
    for (final file in files) {
      try {
        if (file.existsSync()) await file.delete();
      } on FileSystemException {
        // La limpieza diaria lo vuelve a intentar (AttachmentCleaner).
      }
    }
  }
}

/// ¿Son el mismo archivo? (D84)
Future<bool> sameContent(File a, File b) async {
  if (!a.existsSync() || !b.existsSync()) return false;
  if (await a.length() != await b.length()) return false;
  return await sha256.bind(a.openRead()).first ==
      await sha256.bind(b.openRead()).first;
}

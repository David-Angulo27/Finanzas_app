import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/ids.dart';
import '../../domain/attachments/attachment.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';

/// Carpeta privada donde se guardan los archivos de los comprobantes.
typedef AttachmentDirectory = Future<Directory> Function();

/// Comprobantes: la fila va en la base de datos y el archivo en una carpeta
/// privada de la app (no visible para otras apps ni para la galería).
final class DriftAttachmentRepository implements AttachmentRepository {
  const DriftAttachmentRepository(this._db, this._directory);

  final AppDatabase _db;
  final AttachmentDirectory _directory;

  @override
  Stream<List<Attachment>> watch(String transactionId) =>
      (_db.select(_db.attachmentTable)
            ..where((a) => a.transactionId.equals(transactionId))
            ..orderBy([(a) => OrderingTerm.asc(a.createdAt)]))
          .watch()
          .map((rows) => [for (final r in rows) _toDomain(r)]);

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
  Future<String> add(String transactionId, AttachmentFile file) async {
    final id = newId();
    final fileName = '$id${AttachmentRules.extensionFor(file.mimeType)}';
    final dir = await _directory();
    final target = File(p.join(dir.path, fileName));
    var written = false;
    try {
      await _db.transaction(() async {
        final tx = await (_db.select(
          _db.transactionTable,
        )..where((t) => t.id.equals(transactionId))).getSingleOrNull();
        if (tx == null || tx.deletedAt != null) {
          throw const DomainException('El movimiento no existe.');
        }
        final count = await _db
            .customSelect(
              'SELECT COUNT(*) AS n FROM attachments WHERE transaction_id = ?',
              variables: [Variable.withString(transactionId)],
            )
            .getSingle();
        final name = AttachmentRules.validate(
          file,
          existingCount: count.read<int>('n'),
        );
        await dir.create(recursive: true);
        await target.writeAsBytes(file.bytes, flush: true);
        written = true;
        await _db
            .into(_db.attachmentTable)
            .insert(
              AttachmentTableCompanion.insert(
                id: id,
                transactionId: transactionId,
                fileName: fileName,
                originalName: name,
                mimeType: file.mimeType,
                sizeBytes: file.bytes.length,
              ),
            );
      });
    } on Object {
      // Sin fila no debe quedar un archivo huérfano.
      if (written && target.existsSync()) await target.delete();
      rethrow;
    }
    return id;
  }

  @override
  Future<void> delete(String attachmentId) async {
    final row = await (_db.select(
      _db.attachmentTable,
    )..where((a) => a.id.equals(attachmentId))).getSingleOrNull();
    if (row == null) return;
    await (_db.delete(
      _db.attachmentTable,
    )..where((a) => a.id.equals(attachmentId))).go();
    final file = File(p.join((await _directory()).path, row.fileName));
    if (file.existsSync()) await file.delete();
  }

  @override
  Future<String> pathOf(Attachment attachment) async =>
      p.join((await _directory()).path, attachment.fileName);
}

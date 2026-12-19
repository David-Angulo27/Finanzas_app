import 'dart:io';

import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../domain/ledger/transaction.dart';
import '../database/app_database.dart';
import 'drift_attachment_repository.dart';

/// Borra de verdad los movimientos eliminados hace más de [deletedRetention]
/// (D76), con sus partidas, comprobantes y lo que se leyó del mensaje. Un
/// eliminado ya no cuenta en ningún saldo, así que nada cambia.
final class DeletedPurge {
  const DeletedPurge(this._db, this._attachments);

  final AppDatabase _db;
  final AttachmentDirectory _attachments;

  /// Cuántos se borraron.
  Future<int> run(DateTime now) async {
    final limit = now.subtract(deletedRetention);
    final rows = await (_db.select(
      _db.transactionTable,
    )..where((t) => t.deletedAt.isNotNull())).get();
    final due = {
      for (final r in rows)
        if (r.deletedAt!.isBefore(limit)) r.id,
    };
    if (due.isEmpty) return 0;

    // Un gasto espera a que se borren sus devoluciones.
    final refunds = await (_db.select(
      _db.transactionTable,
    )..where((t) => t.refundOfId.isIn(due))).get();
    due.removeAll([
      for (final r in refunds)
        if (!due.contains(r.id)) r.refundOfId,
    ]);

    // Primero los archivos: si se interrumpe, la próxima vez termina.
    final files = await (_db.select(
      _db.attachmentTable,
    )..where((a) => a.transactionId.isIn(due))).get();
    if (files.isNotEmpty) {
      final dir = await _attachments();
      for (final f in files) {
        final file = File(p.join(dir.path, f.fileName));
        if (file.existsSync()) await file.delete();
      }
    }

    await _db.transaction(() async {
      await (_db.delete(
        _db.detectedTransactionTable,
      )..where((t) => t.transactionId.isIn(due))).go();
      // Las devoluciones antes que sus gastos. Lo demás (partidas, cuotas,
      // repartos, filas de comprobantes) se borra en cascada.
      await (_db.delete(
        _db.transactionTable,
      )..where((t) => t.id.isIn(due) & t.refundOfId.isNotNull())).go();
      await (_db.delete(
        _db.transactionTable,
      )..where((t) => t.id.isIn(due))).go();
    });
    return due.length;
  }
}

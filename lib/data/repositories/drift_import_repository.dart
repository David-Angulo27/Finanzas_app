import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../domain/errors.dart';
import '../../domain/import/import_batch.dart';
import '../../domain/ledger/transaction.dart';
import '../database/app_database.dart';
import 'drift_ledger_repository.dart';
import 'funds_guard.dart';

final class DriftImportRepository implements ImportRepository {
  const DriftImportRepository(this._db, this._ledger);

  final AppDatabase _db;
  final DriftLedgerRepository _ledger;

  @override
  Stream<List<ImportBatch>> watchBatches() =>
      (_db.select(
        _db.importBatchTable,
      )..orderBy([(b) => OrderingTerm.desc(b.createdAt)])).watch().map(
        (rows) => [
          for (final r in rows)
            ImportBatch(
              id: r.id,
              fileName: r.fileName,
              rowCount: r.rowCount,
              createdAt: r.createdAt,
              undoneAt: r.undoneAt,
            ),
        ],
      );

  @override
  Future<String> importDrafts(String fileName, List<TransactionDraft> drafts) =>
      _db.transaction(() async {
        if (drafts.isEmpty) {
          throw const DomainException(
            'No hay movimientos válidos para importar.',
          );
        }
        final id = newId();
        final name = fileName.trim().isEmpty ? 'archivo' : fileName.trim();
        await _db
            .into(_db.importBatchTable)
            .insert(
              ImportBatchTableCompanion.insert(
                id: id,
                fileName: name.length > 200 ? name.substring(0, 200) : name,
                rowCount: drafts.length,
              ),
            );
        await _ledger.recordAll(drafts, importBatchId: id);
        return id;
      });

  @override
  Future<void> undo(String batchId) => guardFunds(_db, () async {
    final batch = await (_db.select(
      _db.importBatchTable,
    )..where((b) => b.id.equals(batchId))).getSingleOrNull();
    if (batch == null) throw const DomainException('La importación no existe.');
    if (batch.undoneAt != null) {
      throw const DomainException('Esta importación ya se deshizo.');
    }
    final now = DateTime.now();
    await (_db.update(
          _db.transactionTable,
        )..where((t) => t.importBatchId.equals(batchId) & t.deletedAt.isNull()))
        .write(
          TransactionTableCompanion(
            deletedAt: Value(now),
            updatedAt: Value(now),
          ),
        );
    await (_db.update(
      _db.importBatchTable,
    )..where((b) => b.id.equals(batchId))).write(
      ImportBatchTableCompanion(undoneAt: Value(now), updatedAt: Value(now)),
    );
  });
}

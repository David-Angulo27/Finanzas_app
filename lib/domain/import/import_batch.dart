import '../ledger/transaction.dart';

/// Una importación hecha: de qué archivo, cuántos movimientos y si se
/// deshizo.
final class ImportBatch {
  const ImportBatch({
    required this.id,
    required this.fileName,
    required this.rowCount,
    required this.createdAt,
    this.undoneAt,
  });

  final String id;
  final String fileName;
  final int rowCount;
  final DateTime createdAt;
  final DateTime? undoneAt;

  bool get isUndone => undoneAt != null;
}

abstract interface class ImportRepository {
  /// Importaciones, la más reciente primero.
  Stream<List<ImportBatch>> watchBatches();

  /// Registra todos los borradores en una sola transacción (todos o
  /// ninguno) y devuelve el id del lote.
  Future<String> importDrafts(String fileName, List<TransactionDraft> drafts);

  /// Elimina (con borrado lógico) todos los movimientos del lote. Los
  /// saldos vuelven a como estaban antes de importar.
  Future<void> undo(String batchId);
}

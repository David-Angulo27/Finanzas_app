import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/errors.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/reconciliation/reconciliation.dart';
import '../database/app_database.dart';
import 'mappers.dart';

/// Conciliaciones. El ajuste se registra a través de [LedgerRepository]
/// (mismas reglas que cualquier movimiento) dentro de la misma transacción
/// de base de datos que la conciliación: o queda todo, o nada.
final class DriftReconciliationRepository implements ReconciliationRepository {
  const DriftReconciliationRepository(this._db, this._ledger);

  final AppDatabase _db;
  final LedgerRepository _ledger;

  /// Versión SQL de `ReconciliationRules.balanceAt` (las pruebas verifican
  /// que coinciden).
  @override
  Future<Money> balanceAt(String accountId, LocalDate date) async {
    final row = await _db
        .customSelect(
          'SELECT a.currency_code, a.opening_balance + COALESCE(('
          '  SELECT SUM(e.amount) FROM entries e '
          '  JOIN transactions t ON t.id = e.transaction_id '
          '  WHERE e.account_id = a.id AND t.deleted_at IS NULL '
          '  AND t.date <= ?2'
          '), 0) AS balance '
          'FROM accounts a WHERE a.id = ?1',
          variables: [
            Variable.withString(accountId),
            Variable.withString(date.toIso()),
          ],
        )
        .getSingleOrNull();
    if (row == null) throw const DomainException('La cuenta no existe.');
    return Money(row.read<int>('balance'), row.read<String>('currency_code'));
  }

  @override
  Future<Reconciliation> reconcile(ReconciliationInput input) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _db.accountTable,
        )..where((a) => a.id.equals(input.accountId))).getSingleOrNull();
        if (row == null) throw const DomainException('La cuenta no existe.');
        final account = row.toDomain();
        final appBalance = await balanceAt(account.id, input.date);
        final draft = ReconciliationRules.adjustmentFor(
          account: account,
          date: input.date,
          appBalance: appBalance,
          realBalance: input.realBalance,
          reason: input.reason,
        );
        final adjustmentId = draft == null ? null : await _ledger.record(draft);
        final id = newId();
        await _db
            .into(_db.reconciliationTable)
            .insert(
              ReconciliationTableCompanion.insert(
                id: id,
                accountId: account.id,
                date: input.date,
                appBalance: appBalance.minor,
                realBalance: input.realBalance.minor,
                currencyCode: account.currencyCode,
                adjustmentId: Value(adjustmentId),
              ),
            );
        return Reconciliation(
          id: id,
          accountId: account.id,
          date: input.date,
          appBalance: appBalance,
          realBalance: input.realBalance,
          adjustmentId: adjustmentId,
        );
      });

  @override
  Stream<List<Reconciliation>> watchAll() => _db
      .customSelect(
        // Un ajuste eliminado hace tiempo ya no existe (D76): lo delata que
        // los saldos no coincidieran.
        'SELECT r.*, (t.deleted_at IS NOT NULL OR (r.adjustment_id IS NULL '
        'AND r.app_balance <> r.real_balance)) AS adjustment_deleted '
        'FROM reconciliations r '
        'LEFT JOIN transactions t ON t.id = r.adjustment_id '
        'ORDER BY r.date DESC, r.created_at DESC',
        readsFrom: {_db.reconciliationTable, _db.transactionTable},
      )
      .watch()
      .map(
        (rows) => [
          for (final r in rows)
            () {
              final row = _db.reconciliationTable.map(r.data);
              return Reconciliation(
                id: row.id,
                accountId: row.accountId,
                date: row.date,
                appBalance: Money(row.appBalance, row.currencyCode),
                realBalance: Money(row.realBalance, row.currencyCode),
                adjustmentId: row.adjustmentId,
                adjustmentDeleted: r.read<bool>('adjustment_deleted'),
              );
            }(),
        ],
      );
}

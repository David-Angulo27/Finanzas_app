import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/categories/category.dart';
import '../../domain/errors.dart';
import '../../domain/ledger/ledger_rules.dart';
import '../../domain/ledger/transaction.dart';
import '../database/app_database.dart';
import 'mappers.dart';

/// Registro de operaciones. Toda escritura:
/// 1. ocurre dentro de una transacción de base de datos (todo o nada);
/// 2. pasa por `LedgerRules`, que valida y genera las partidas.
final class DriftLedgerRepository implements LedgerRepository {
  const DriftLedgerRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<TransactionView>> watchTransactions() => _db
      .customSelect(
        'SELECT t.id, t.type, t.date, t.description, t.category_id, '
        '  c.name AS category_name, c.emoji AS category_emoji, '
        '  e.account_id, a.name AS account_name, e.amount, e.currency_code '
        'FROM transactions t '
        'JOIN entries e ON e.transaction_id = t.id '
        'JOIN accounts a ON a.id = e.account_id '
        'LEFT JOIN categories c ON c.id = t.category_id '
        'WHERE t.deleted_at IS NULL '
        'ORDER BY t.date DESC, t.created_at DESC, t.id DESC, e.amount ASC',
        readsFrom: {
          _db.transactionTable,
          _db.entryTable,
          _db.accountTable,
          _db.categoryTable,
        },
      )
      .watch()
      .map(_group);

  /// Agrupa las filas (una por partida) en operaciones, conservando el orden.
  static List<TransactionView> _group(List<QueryRow> rows) {
    final result = <TransactionView>[];
    String? currentId;
    late List<TransactionLine> lines;
    for (final r in rows) {
      final id = r.read<String>('id');
      if (id != currentId) {
        currentId = id;
        lines = [];
        result.add(
          TransactionView(
            id: id,
            type: TransactionType.values.byName(r.read<String>('type')),
            date: LocalDate.parse(r.read<String>('date')),
            description: r.readNullable<String>('description'),
            categoryId: r.readNullable<String>('category_id'),
            categoryName: r.readNullable<String>('category_name'),
            categoryEmoji: r.readNullable<String>('category_emoji'),
            lines: lines,
          ),
        );
      }
      lines.add(
        TransactionLine(
          accountId: r.read<String>('account_id'),
          accountName: r.read<String>('account_name'),
          amount: Money(r.read<int>('amount'), r.read<String>('currency_code')),
        ),
      );
    }
    return result;
  }

  @override
  Future<String> record(TransactionDraft draft) => _db.transaction(() async {
    final entries = await _validate(draft);
    final id = newId();
    await _db
        .into(_db.transactionTable)
        .insert(
          TransactionTableCompanion.insert(
            id: id,
            type: draft.type,
            date: draft.date,
            description: Value(cleanOptional(draft.description)),
            categoryId: Value(LedgerRules.categoryOf(draft)),
          ),
        );
    await _insertEntries(id, entries);
    return id;
  });

  @override
  Future<void> update(String id, TransactionDraft draft) =>
      _db.transaction(() async {
        final previous = await _currentDraft(id);
        final entries = await _validate(draft, previous: previous);
        await (_db.update(
          _db.transactionTable,
        )..where((t) => t.id.equals(id))).write(
          TransactionTableCompanion(
            type: Value(draft.type),
            date: Value(draft.date),
            description: Value(cleanOptional(draft.description)),
            categoryId: Value(LedgerRules.categoryOf(draft)),
            updatedAt: Value(DateTime.now()),
          ),
        );
        // Las partidas se reemplazan completas: así un cambio de importe,
        // cuenta o tipo nunca deja restos de la versión anterior.
        await (_db.delete(
          _db.entryTable,
        )..where((e) => e.transactionId.equals(id))).go();
        await _insertEntries(id, entries);
      });

  @override
  Future<void> delete(String id) => _setDeleted(id, DateTime.now());

  @override
  Future<void> undoDelete(String id) => _setDeleted(id, null);

  Future<void> _setDeleted(String id, DateTime? when) async {
    final n =
        await (_db.update(
          _db.transactionTable,
        )..where((t) => t.id.equals(id))).write(
          TransactionTableCompanion(
            deletedAt: Value(when),
            updatedAt: Value(DateTime.now()),
          ),
        );
    if (n != 1) throw const DomainException('El movimiento no existe.');
  }

  Future<List<Entry>> _validate(
    TransactionDraft draft, {
    TransactionDraft? previous,
  }) async {
    final accounts = {
      for (final r in await _db.select(_db.accountTable).get())
        r.id: r.toDomain(),
    };
    final categories = <String, Category>{
      for (final r in await _db.select(_db.categoryTable).get())
        r.id: r.toDomain(),
    };
    return LedgerRules.buildEntries(
      draft,
      accounts: accounts,
      categories: categories,
      previous: previous,
    );
  }

  Future<void> _insertEntries(String transactionId, List<Entry> entries) =>
      _db.batch((b) {
        b.insertAll(_db.entryTable, [
          for (final e in entries)
            EntryTableCompanion.insert(
              id: newId(),
              transactionId: transactionId,
              accountId: e.accountId,
              amount: e.amount.minor,
              currencyCode: e.amount.currencyCode,
            ),
        ]);
      });

  Future<TransactionDraft> _currentDraft(String id) async {
    final tx = await (_db.select(
      _db.transactionTable,
    )..where((t) => t.id.equals(id) & t.deletedAt.isNull())).getSingleOrNull();
    if (tx == null) throw const DomainException('El movimiento no existe.');
    final entries = await (_db.select(
      _db.entryTable,
    )..where((e) => e.transactionId.equals(id))).get();
    return TransactionView(
      id: tx.id,
      type: tx.type,
      date: tx.date,
      description: tx.description,
      categoryId: tx.categoryId,
      lines: [
        for (final e in entries)
          TransactionLine(
            accountId: e.accountId,
            accountName: '',
            amount: Money(e.amount, e.currencyCode),
          ),
      ],
    ).toDraft();
  }
}

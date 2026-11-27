import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/accounts/debit_card.dart';
import '../../domain/cards/card_cycle.dart';
import '../../domain/cards/installment_schedule.dart';
import '../../domain/categories/category.dart';
import '../../domain/errors.dart';
import '../../domain/ledger/ledger_rules.dart';
import '../../domain/ledger/transaction.dart';
import '../database/app_database.dart';
import 'mappers.dart';

/// Condición SQL "la cuota `i` está pagada": a mano, o por un pago de
/// tarjeta que no fue eliminado. Si el pago se elimina, la cuota vuelve a
/// quedar pendiente sin tocar la tabla de cuotas.
const installmentPaidSql =
    '(i.paid_manually_on IS NOT NULL OR EXISTS ('
    'SELECT 1 FROM transactions pt '
    'WHERE pt.id = i.paid_by_transaction_id AND pt.deleted_at IS NULL))';

/// Registro de operaciones. Toda escritura:
/// 1. ocurre dentro de una transacción de base de datos (todo o nada);
/// 2. pasa por `LedgerRules`, que valida y genera las partidas.
/// Cuentas y categorías para validar con `LedgerRules`.
typedef _RulesContext = ({
  Map<String, Account> accounts,
  Map<String, Category> categories,
});

final class DriftLedgerRepository implements LedgerRepository {
  const DriftLedgerRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<TransactionView>> watchTransactions() => _db
      .customSelect(
        'SELECT t.id, t.type, t.date, t.description, t.category_id, '
        '  t.recurring_rule_id, t.debit_card_id, '
        '  d.name AS debit_card_name, d.last_digits AS debit_card_digits, '
        '  c.name AS category_name, c.emoji AS category_emoji, '
        '  e.account_id, a.name AS account_name, a.kind AS account_kind, '
        '  e.amount, e.currency_code, '
        '  (SELECT COUNT(*) FROM installment_plans p '
        '   JOIN installments i ON i.plan_id = p.id '
        '   WHERE p.transaction_id = t.id) AS installment_count '
        'FROM transactions t '
        'JOIN entries e ON e.transaction_id = t.id '
        'JOIN accounts a ON a.id = e.account_id '
        'LEFT JOIN categories c ON c.id = t.category_id '
        'LEFT JOIN debit_cards d ON d.id = t.debit_card_id '
        'WHERE t.deleted_at IS NULL '
        'ORDER BY t.date DESC, t.created_at DESC, t.id DESC, e.amount ASC',
        readsFrom: {
          _db.transactionTable,
          _db.entryTable,
          _db.accountTable,
          _db.categoryTable,
          _db.installmentPlanTable,
          _db.installmentTable,
          _db.debitCardTable,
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
            installmentCount: _countOrNull(r.read<int>('installment_count')),
            recurringRuleId: r.readNullable<String>('recurring_rule_id'),
            debitCardId: r.readNullable<String>('debit_card_id'),
            debitCardLabel: switch (r.readNullable<String>('debit_card_name')) {
              null => null,
              final name => DebitCard.labelFor(
                name,
                r.readNullable<String>('debit_card_digits'),
              ),
            },
            lines: lines,
          ),
        );
      }
      lines.add(
        TransactionLine(
          accountId: r.read<String>('account_id'),
          accountName: r.read<String>('account_name'),
          amount: Money(r.read<int>('amount'), r.read<String>('currency_code')),
          isCreditCard:
              r.read<String>('account_kind') == AccountKind.creditCard.name,
        ),
      );
    }
    return result;
  }

  static int? _countOrNull(int n) => n == 0 ? null : n;

  @override
  Future<void> validate(TransactionDraft draft) => _validate(draft);

  @override
  Future<String> record(TransactionDraft draft) =>
      _db.transaction(() => _insert(draft));

  /// Registra todos los borradores en UNA transacción: si uno falla, no se
  /// registra ninguno. Se usa para importar archivos.
  Future<void> recordAll(
    List<TransactionDraft> drafts, {
    String? importBatchId,
  }) => _db.transaction(() async {
    // Cuentas y categorías no cambian durante la importación: se leen una vez.
    final context = await _loadContext();
    for (final draft in drafts) {
      await _insert(draft, importBatchId: importBatchId, context: context);
    }
  });

  Future<String> _insert(
    TransactionDraft draft, {
    String? importBatchId,
    _RulesContext? context,
  }) async {
    final entries = await _validate(draft, context: context);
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
            debitCardId: Value(draft.debitCardId),
            importBatchId: Value(importBatchId),
          ),
        );
    await _insertEntries(id, entries);
    if (draft case ExpenseDraft(installments: > 1)) {
      await _createPlan(id, draft);
    }
    return id;
  }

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
            debitCardId: Value(draft.debitCardId),
            updatedAt: Value(DateTime.now()),
          ),
        );
        // Las partidas se reemplazan completas: así un cambio de importe,
        // cuenta o tipo nunca deja restos de la versión anterior.
        await (_db.delete(
          _db.entryTable,
        )..where((e) => e.transactionId.equals(id))).go();
        await _insertEntries(id, entries);
        await _syncPlan(id, previous, draft);
        await _syncPaymentLinks(id, previous, draft);
      });

  /// Mantiene el plan de cuotas coherente con la compra editada.
  Future<void> _syncPlan(
    String id,
    TransactionDraft previous,
    TransactionDraft draft,
  ) async {
    final scheduleUnchanged =
        previous is ExpenseDraft &&
        draft is ExpenseDraft &&
        previous.accountId == draft.accountId &&
        previous.amount == draft.amount &&
        previous.date == draft.date &&
        previous.installments == draft.installments;
    if (scheduleUnchanged) return;

    final plan = await (_db.select(
      _db.installmentPlanTable,
    )..where((p) => p.transactionId.equals(id))).getSingleOrNull();
    if (plan != null) {
      final paid = await _db
          .customSelect(
            'SELECT EXISTS(SELECT 1 FROM installments i '
            'WHERE i.plan_id = ? AND $installmentPaidSql) AS paid',
            variables: [Variable.withString(plan.id)],
          )
          .getSingle();
      if (paid.read<bool>('paid')) {
        throw const DomainException(
          'Esta compra ya tiene cuotas pagadas: no se puede cambiar el '
          'importe, la tarjeta, la fecha ni el número de cuotas. Sí puedes '
          'cambiar la descripción y la categoría.',
        );
      }
      await (_db.delete(
        _db.installmentPlanTable,
      )..where((p) => p.id.equals(plan.id))).go();
    }
    if (draft case ExpenseDraft(installments: > 1)) {
      await _createPlan(id, draft);
    }
  }

  /// Si un pago de tarjeta deja de serlo o cambia de tarjeta, las cuotas que
  /// cubría vuelven a quedar pendientes.
  Future<void> _syncPaymentLinks(
    String id,
    TransactionDraft previous,
    TransactionDraft draft,
  ) async {
    if (previous is! CardPaymentDraft) return;
    if (draft is CardPaymentDraft && draft.cardId == previous.cardId) return;
    await (_db.update(
      _db.installmentTable,
    )..where((i) => i.paidByTransactionId.equals(id))).write(
      const InstallmentTableCompanion(paidByTransactionId: Value(null)),
    );
  }

  Future<void> _createPlan(String transactionId, ExpenseDraft draft) async {
    final details = await (_db.select(
      _db.cardDetailsTable,
    )..where((d) => d.accountId.equals(draft.accountId))).getSingleOrNull();
    if (details == null) {
      throw const DomainException(
        'Configura los días de corte y de pago de la tarjeta para poder '
        'diferir compras a cuotas.',
      );
    }
    final cycle = CardCycle(
      statementDay: details.statementDay,
      dueDay: details.dueDay,
    );
    final schedule = InstallmentSchedule.build(
      total: draft.amount,
      count: draft.installments,
      firstDue: cycle.firstDueFor(draft.date),
      cycle: cycle,
    );
    final planId = newId();
    await _db
        .into(_db.installmentPlanTable)
        .insert(
          InstallmentPlanTableCompanion.insert(
            id: planId,
            transactionId: transactionId,
            cardId: draft.accountId,
          ),
        );
    await _db.batch((b) {
      b.insertAll(_db.installmentTable, [
        for (final i in schedule)
          InstallmentTableCompanion.insert(
            id: newId(),
            planId: planId,
            number: i.number,
            dueDate: i.dueDate,
            principal: i.principal.minor,
          ),
      ]);
    });
  }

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

  Future<_RulesContext> _loadContext() async => (
    accounts: {
      for (final r in await _db.select(_db.accountTable).get())
        r.id: r.toDomain(),
    },
    categories: <String, Category>{
      for (final r in await _db.select(_db.categoryTable).get())
        r.id: r.toDomain(),
    },
  );

  Future<List<Entry>> _validate(
    TransactionDraft draft, {
    TransactionDraft? previous,
    _RulesContext? context,
  }) async {
    final (:accounts, :categories) = context ?? await _loadContext();
    final debitCards = <String, DebitCard>{
      if (draft.debitCardId case final id?)
        for (final r in await (_db.select(
          _db.debitCardTable,
        )..where((c) => c.id.equals(id))).get())
          r.id: r.toDomain(),
    };
    return LedgerRules.buildEntries(
      draft,
      accounts: accounts,
      categories: categories,
      debitCards: debitCards,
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
    final count = await _db
        .customSelect(
          'SELECT COUNT(*) AS n FROM installment_plans p '
          'JOIN installments i ON i.plan_id = p.id WHERE p.transaction_id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return TransactionView(
      id: tx.id,
      type: tx.type,
      date: tx.date,
      description: tx.description,
      categoryId: tx.categoryId,
      debitCardId: tx.debitCardId,
      installmentCount: _countOrNull(count.read<int>('n')),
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

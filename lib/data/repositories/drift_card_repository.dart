import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/cards/card.dart';
import '../../domain/cards/card_cycle.dart';
import '../../domain/cards/card_rules.dart';
import '../../domain/cards/cash_advance.dart';
import '../../domain/cards/installment_terms.dart';
import '../../domain/categories/category.dart';
import '../../domain/errors.dart';
import '../../domain/institutions/account_look.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/recurring/recurring.dart';
import '../database/app_database.dart';
import 'account_names.dart';
import 'charge_category.dart';
import 'drift_ledger_repository.dart';
import 'drift_rates_repository.dart';
import 'mappers.dart';

/// Tarjetas de crédito, compras a cuotas y cuota de manejo.
///
/// Las operaciones de dinero (pagos, cargos) se registran a través de
/// [LedgerRepository], dentro de la misma transacción de base de datos que
/// las marcas de cuotas: o queda todo, o nada.
final class DriftCardRepository implements CardRepository {
  const DriftCardRepository(this._db, this._ledger);

  final AppDatabase _db;
  final LedgerRepository _ledger;

  Set<ResultSetImplementation<dynamic, dynamic>> get _allTables => {
    _db.accountTable,
    _db.cardDetailsTable,
    _db.entryTable,
    _db.transactionTable,
    _db.installmentPlanTable,
    _db.installmentTable,
  };

  @override
  Stream<List<CardSummary>> watchCards() => _db
      .customSelect(
        'SELECT a.*, d.credit_limit, d.statement_day, d.due_day, '
        '  d.fee_amount, d.fee_frequency, d.fee_next_date, '
        '  a.opening_balance + COALESCE(('
        '    SELECT SUM(e.amount) FROM entries e '
        '    JOIN transactions t ON t.id = e.transaction_id '
        '    WHERE e.account_id = a.id AND t.deleted_at IS NULL'
        '  ), 0) AS balance '
        'FROM accounts a JOIN card_details d ON d.account_id = a.id '
        'ORDER BY a.archived_at IS NOT NULL, a.sort_order, a.name',
        readsFrom: _allTables,
      )
      .watch()
      .asyncMap((rows) async {
        final pending = await _pendingInstallments();
        return [
          for (final row in rows)
            () {
              final account = _db.accountTable.map(row.data).toDomain();
              return CardSummary(
                account: account,
                details: _details(row, account.currencyCode),
                balance: Money(row.read<int>('balance'), account.currencyCode),
                pendingInstallments: pending[account.id] ?? const [],
              );
            }(),
        ];
      });

  CardDetails _details(QueryRow row, String currency) {
    final feeAmount = row.readNullable<int>('fee_amount');
    return CardDetails(
      creditLimit: Money(row.read<int>('credit_limit'), currency),
      statementDay: row.read<int>('statement_day'),
      dueDay: row.read<int>('due_day'),
      fee: feeAmount == null
          ? null
          : HandlingFee(
              amount: Money(feeAmount, currency),
              frequency: FeeFrequency.values.byName(
                row.read<String>('fee_frequency'),
              ),
              nextChargeDate: LocalDate.parse(
                row.read<String>('fee_next_date'),
              ),
            ),
    );
  }

  /// Cuotas pendientes de compras no eliminadas, agrupadas por tarjeta.
  Future<Map<String, List<PendingInstallment>>> _pendingInstallments() async {
    final rows = await _db
        .customSelect(
          'SELECT p.card_id, i.number, i.due_date, i.principal, '
          '  a.currency_code, $_interestColumns '
          'FROM installments i '
          'JOIN installment_plans p ON p.id = i.plan_id '
          'LEFT JOIN transactions t ON t.id = p.transaction_id '
          'JOIN accounts a ON a.id = p.card_id '
          'WHERE $_activePlanSql AND NOT $installmentPaidSql '
          'ORDER BY i.due_date',
        )
        .get();
    final result = <String, List<PendingInstallment>>{};
    for (final r in rows) {
      result
          .putIfAbsent(r.read<String>('card_id'), () => [])
          .add(
            PendingInstallment(
              dueDate: LocalDate.parse(r.read<String>('due_date')),
              principal: Money(
                r.read<int>('principal'),
                r.read<String>('currency_code'),
              ),
              interest: r.read<bool>('interest_recorded') ? null : _interest(r),
            ),
          );
    }
    return result;
  }

  /// Lo que hace falta para estimar los intereses de la cuota `i`: los
  /// términos de su plan `p` y el capital que falta al llegar a ella.
  static const _interestColumns =
      'p.interest_rate, p.interest_basis, p.interest_from, '
      'p.note AS plan_note, '
      '(SELECT SUM(j.principal) FROM installments j '
      ' WHERE j.plan_id = i.plan_id AND j.number >= i.number) '
      ' AS principal_left, '
      'EXISTS (SELECT 1 FROM transactions it '
      ' WHERE it.id = i.interest_transaction_id AND it.deleted_at IS NULL) '
      ' AS interest_recorded';

  static InstallmentTerms _terms(QueryRow r) => installmentTerms(
    rate: r.readNullable<int>('interest_rate'),
    basis: r.readNullable<String>('interest_basis'),
    from: r.read<int>('interest_from'),
    note: r.readNullable<String>('plan_note'),
  );

  static Money? _interest(QueryRow r) {
    final interest = _terms(r).interestFor(
      r.read<int>('number'),
      Money(r.read<int>('principal_left'), r.read<String>('currency_code')),
    );
    return interest.isZero ? null : interest;
  }

  /// Plan vigente: su compra no está eliminada, o es anterior a la app.
  static const _activePlanSql =
      '(p.transaction_id IS NULL OR t.deleted_at IS NULL)';

  @override
  Stream<List<InstallmentPlanView>> watchPlans([String? cardId]) => _db
      .customSelect(
        'SELECT p.id AS plan_id, p.transaction_id, p.prior_paid_count, '
        '  COALESCE(t.date, p.purchase_date, '
        '    (SELECT MIN(due_date) FROM installments WHERE plan_id = p.id)) '
        '    AS date, '
        '  p.priority, '
        '  COALESCE(t.description, p.description) AS description, '
        '  c.name AS category_name, c.emoji AS category_emoji, '
        "  t.type = 'cashAdvance' AS is_advance, "
        '  (SELECT -SUM(fe.amount) FROM transactions f '
        '   JOIN entries fe ON fe.transaction_id = f.id '
        '   WHERE f.fee_of_id = t.id AND f.deleted_at IS NULL) AS advance_fee, '
        '  (SELECT da.name FROM entries de '
        '   JOIN accounts da ON da.id = de.account_id '
        '   WHERE de.transaction_id = t.id AND de.amount > 0 '
        "   AND t.type = 'cashAdvance') AS to_account_name, "
        '  a.id AS card_id, a.name AS card_name, a.currency_code, '
        '  i.id, i.number, i.due_date, i.principal, '
        '  i.paid_by_transaction_id, i.paid_manually_on, '
        '  $_interestColumns, '
        '  $installmentPaidSql AS is_paid '
        'FROM installment_plans p '
        'LEFT JOIN transactions t ON t.id = p.transaction_id '
        'JOIN accounts a ON a.id = p.card_id '
        'JOIN installments i ON i.plan_id = p.id '
        'LEFT JOIN categories c ON c.id = t.category_id '
        'WHERE ${cardId == null ? '' : 'p.card_id = ? AND '}$_activePlanSql '
        'ORDER BY date DESC, t.created_at DESC, p.id, i.number',
        variables: [if (cardId != null) Variable.withString(cardId)],
        readsFrom: {..._allTables, _db.categoryTable},
      )
      .watch()
      .map(_groupPlans);

  static List<InstallmentPlanView> _groupPlans(List<QueryRow> rows) {
    final plans = <InstallmentPlanView>[];
    String? currentId;
    late List<InstallmentView> installments;
    late QueryRow head;

    void close() {
      if (currentId == null) return;
      final currency = head.read<String>('currency_code');
      plans.add(
        InstallmentPlanView(
          id: currentId,
          cardId: head.read<String>('card_id'),
          cardName: head.read<String>('card_name'),
          transactionId: head.readNullable<String>('transaction_id'),
          priorPaidCount: head.read<int>('prior_paid_count'),
          terms: _terms(head),
          priority: RecurringPriority.values.byName(
            head.read<String>('priority'),
          ),
          purchaseDate: LocalDate.parse(head.read<String>('date')),
          total: installments.fold(
            Money.zero(currency),
            (s, i) => s + i.principal,
          ),
          description: head.readNullable<String>('description'),
          categoryName: head.readNullable<String>('category_name'),
          categoryEmoji: head.readNullable<String>('category_emoji'),
          isAdvance: head.readNullable<bool>('is_advance') ?? false,
          advanceFee: switch (head.readNullable<int>('advance_fee')) {
            final fee? when fee > 0 => Money(fee, currency),
            _ => null,
          },
          toAccountName: head.readNullable<String>('to_account_name'),
          installments: installments,
        ),
      );
    }

    for (final r in rows) {
      final planId = r.read<String>('plan_id');
      if (planId != currentId) {
        close();
        currentId = planId;
        head = r;
        installments = [];
      }
      final manual = r.readNullable<String>('paid_manually_on');
      installments.add(
        InstallmentView(
          id: r.read<String>('id'),
          number: r.read<int>('number'),
          dueDate: LocalDate.parse(r.read<String>('due_date')),
          principal: Money(
            r.read<int>('principal'),
            r.read<String>('currency_code'),
          ),
          isPaid: r.read<bool>('is_paid'),
          interest: _interest(r),
          isInterestRecorded: r.read<bool>('interest_recorded'),
          paidByTransactionId: r.readNullable<String>('paid_by_transaction_id'),
          paidManuallyOn: manual == null ? null : LocalDate.parse(manual),
        ),
      );
    }
    close();
    return plans;
  }

  @override
  Future<String> create(CardInput input) => _db.transaction(() async {
    CardRules.validate(input);
    final name = cleanName(input.name, what: 'tarjeta');
    await _checkUniqueName(name);
    final id = newId();
    final maxOrder = await _db
        .customSelect('SELECT COALESCE(MAX(sort_order), 0) AS m FROM accounts')
        .getSingle();
    await _db
        .into(_db.accountTable)
        .insert(
          AccountTableCompanion.insert(
            id: id,
            name: name,
            kind: AccountKind.creditCard,
            currencyCode: input.currencyCode,
            // La deuda inicial es el saldo inicial negativo de la tarjeta.
            openingBalance: Value(-input.currentDebt.minor),
            openingDate: input.openingDate,
            institution: Value(cleanOptional(input.institution)),
            lastDigits: Value(cleanLastDigits(input.lastDigits)),
            sortOrder: Value(maxOrder.read<int>('m') + 1),
          ).withLook(
            input.look ??
                AccountLook.detected(
                  name: name,
                  institution: input.institution,
                  isCard: true,
                ),
          ),
        );
    await _db
        .into(_db.cardDetailsTable)
        .insert(
          CardDetailsTableCompanion.insert(
            accountId: id,
            creditLimit: input.creditLimit.minor,
            statementDay: input.statementDay,
            dueDay: input.dueDay,
            feeAmount: Value(input.fee?.amount.minor),
            feeFrequency: Value(input.fee?.frequency),
            feeNextDate: Value(input.fee?.nextChargeDate),
          ),
        );
    return id;
  });

  @override
  Future<void> update(String cardId, CardInput input) =>
      _db.transaction(() async {
        CardRules.validate(input);
        final current = await (_db.select(
          _db.accountTable,
        )..where((a) => a.id.equals(cardId))).getSingleOrNull();
        if (current == null || current.kind != AccountKind.creditCard) {
          throw const DomainException('La tarjeta no existe.');
        }
        final name = cleanName(input.name, what: 'tarjeta');
        await _checkUniqueName(name, exceptId: cardId);
        if (input.currencyCode != current.currencyCode) {
          final used = await _db
              .customSelect(
                'SELECT EXISTS(SELECT 1 FROM entries WHERE account_id = ?) '
                'AS used',
                variables: [Variable.withString(cardId)],
              )
              .getSingle();
          if (used.read<bool>('used')) {
            throw const DomainException(
              'No se puede cambiar la moneda de una tarjeta con movimientos.',
            );
          }
        }
        final now = DateTime.now();
        final changes = AccountTableCompanion(
          name: Value(name),
          currencyCode: Value(input.currencyCode),
          openingBalance: Value(-input.currentDebt.minor),
          openingDate: Value(input.openingDate),
          institution: Value(cleanOptional(input.institution)),
          lastDigits: Value(cleanLastDigits(input.lastDigits)),
          updatedAt: Value(now),
        );
        await (_db.update(
          _db.accountTable,
        )..where((a) => a.id.equals(cardId))).write(switch (input.look) {
          null => changes,
          final look => changes.withLook(look),
        });
        // Cambiar los días de corte/pago no mueve las cuotas ya calculadas:
        // reflejan lo que el banco programó al momento de la compra.
        await (_db.update(
          _db.cardDetailsTable,
        )..where((d) => d.accountId.equals(cardId))).write(
          CardDetailsTableCompanion(
            creditLimit: Value(input.creditLimit.minor),
            statementDay: Value(input.statementDay),
            dueDay: Value(input.dueDay),
            feeAmount: Value(input.fee?.amount.minor),
            feeFrequency: Value(input.fee?.frequency),
            feeNextDate: Value(input.fee?.nextChargeDate),
            updatedAt: Value(now),
          ),
        );
      });

  @override
  Future<String> recordPayment(
    CardPaymentDraft draft, {
    Set<String> installmentIds = const {},
    Money? interest,
  }) => _db.transaction(() async {
    if (interest != null && installmentIds.isEmpty) {
      throw const DomainException(
        'Elige las cuotas a las que corresponden los intereses.',
      );
    }
    final interestId = interest == null
        ? null
        : await _ledger.record(
            CardFeeDraft(
              date: draft.date,
              amount: interest,
              cardId: draft.cardId,
              categoryId: await chargeCategoryId(
                _db,
                DefaultCategories.interest,
              ),
              description: 'Intereses de cuotas',
            ),
          );
    final paymentId = await _ledger.record(draft);
    if (installmentIds.isEmpty) return paymentId;

    final ids = installmentIds.toList();
    final placeholders = List.filled(ids.length, '?').join(', ');
    final rows = await _db
        .customSelect(
          'SELECT i.id, p.card_id, $installmentPaidSql AS is_paid '
          'FROM installments i JOIN installment_plans p ON p.id = i.plan_id '
          'LEFT JOIN transactions t ON t.id = p.transaction_id '
          'WHERE $_activePlanSql AND i.id IN ($placeholders)',
          variables: [for (final id in ids) Variable.withString(id)],
        )
        .get();
    if (rows.length != ids.length ||
        rows.any((r) => r.read<String>('card_id') != draft.cardId)) {
      throw const DomainException(
        'Algunas cuotas seleccionadas no pertenecen a esta tarjeta.',
      );
    }
    if (rows.any((r) => r.read<bool>('is_paid'))) {
      throw const DomainException('Alguna de las cuotas ya estaba pagada.');
    }
    await (_db.update(
      _db.installmentTable,
    )..where((i) => i.id.isIn(ids))).write(
      InstallmentTableCompanion(
        paidByTransactionId: Value(paymentId),
        interestTransactionId: interestId == null
            ? const Value.absent()
            : Value(interestId),
      ),
    );
    return paymentId;
  });

  @override
  Future<String> recordCashAdvance(CashAdvanceInput input) => _db.transaction(
    () async {
      input.validate();
      final advance = input.advance;
      final id = await _ledger.record(advance);
      final fee = input.fee;
      if (fee == null) return id;
      final category = await chargeCategoryId(_db, DefaultCategories.interest);
      const what = 'Comisión del avance';
      final feeId = await _ledger.record(switch (input.feeMode) {
        AdvanceFeeMode.financed => CardFeeDraft(
          date: advance.date,
          amount: fee,
          cardId: advance.cardId,
          categoryId: category,
          description: what,
        ),
        AdvanceFeeMode.deducted => ExpenseDraft(
          date: advance.date,
          amount: fee,
          accountId: advance.toAccountId,
          categoryId: category,
          description: what,
        ),
      });
      await (_db.update(_db.transactionTable)..where((t) => t.id.equals(feeId)))
          .write(TransactionTableCompanion(feeOfId: Value(id)));
      return id;
    },
  );

  @override
  Future<String> createLegacyPlan(LegacyPlanInput input) =>
      _db.transaction(() async {
        final card = await _db
            .customSelect(
              'SELECT a.opening_balance, a.currency_code, a.archived_at, '
              '  d.statement_day, d.due_day '
              'FROM accounts a JOIN card_details d ON d.account_id = a.id '
              'WHERE a.id = ?',
              variables: [Variable.withString(input.cardId)],
            )
            .getSingleOrNull();
        if (card == null || card.data['archived_at'] != null) {
          throw const DomainException('La tarjeta no existe o está archivada.');
        }
        final code = card.read<String>('currency_code');
        final other = await _db
            .customSelect(
              'SELECT COALESCE(SUM(i.principal), 0) AS s FROM installments i '
              'JOIN installment_plans p ON p.id = i.plan_id '
              'WHERE p.card_id = ? AND p.transaction_id IS NULL',
              variables: [Variable.withString(input.cardId)],
            )
            .getSingle();
        final schedule = CardRules.legacySchedule(
          input,
          // La deuda inicial es el saldo inicial con el signo cambiado.
          openingDebt: -Money(card.read<int>('opening_balance'), code),
          otherLegacyPending: Money(other.read<int>('s'), code),
          cycle: CardCycle(
            statementDay: card.read<int>('statement_day'),
            dueDay: card.read<int>('due_day'),
          ),
        );
        final planId = newId();
        await _db
            .into(_db.installmentPlanTable)
            .insert(
              InstallmentPlanTableCompanion.insert(
                id: planId,
                cardId: input.cardId,
                description: Value(input.description.trim()),
                purchaseDate: Value(input.purchaseDate),
                priorPaidCount: Value(input.paidCount),
              ).withTerms(input.terms),
            );
        await _rememberRate(input.terms);
        await _db.batch((b) {
          b.insertAll(_db.installmentTable, [
            for (final s in schedule)
              InstallmentTableCompanion.insert(
                id: newId(),
                planId: planId,
                number: s.number,
                dueDate: s.dueDate,
                principal: s.principal.minor,
              ),
          ]);
        });
        return planId;
      });

  @override
  Future<void> updatePlanTerms(String planId, InstallmentTerms terms) =>
      _db.transaction(() async {
        final plan = await _db
            .customSelect(
              'SELECT MAX(i.number) AS n FROM installments i '
              'WHERE i.plan_id = ?',
              variables: [Variable.withString(planId)],
            )
            .getSingle();
        final count = plan.readNullable<int>('n');
        if (count == null) {
          throw const DomainException('La compra a cuotas no existe.');
        }
        terms.validate(count);
        await (_db.update(
          _db.installmentPlanTable,
        )..where((p) => p.id.equals(planId))).write(
          InstallmentPlanTableCompanion(updatedAt: Value(DateTime.now()))
              .withTerms(terms),
        );
        await _rememberRate(terms);
      });

  @override
  Future<void> updatePlanPriority(
    String planId,
    RecurringPriority priority,
  ) async {
    final n =
        await (_db.update(
          _db.installmentPlanTable,
        )..where((p) => p.id.equals(planId))).write(
          InstallmentPlanTableCompanion(
            priority: Value(priority),
            updatedAt: Value(DateTime.now()),
          ),
        );
    if (n != 1) {
      throw const DomainException('La compra a cuotas no existe.');
    }
  }

  Future<void> _rememberRate(InstallmentTerms terms) async {
    if (terms.rate case final rate?) {
      await DriftRatesRepository(_db).saveInterestRate(rate, note: terms.note);
    }
  }

  @override
  Future<void> deleteLegacyPlan(String planId) async {
    final n = await (_db.delete(
      _db.installmentPlanTable,
    )..where((p) => p.id.equals(planId) & p.transactionId.isNull())).go();
    if (n != 1) {
      throw const DomainException(
        'Solo se eliminan así los planes anteriores a la app. Una compra a '
        'cuotas se elimina desde el historial.',
      );
    }
  }

  @override
  Future<void> setInstallmentPaidManually(
    String installmentId, {
    required LocalDate? paidOn,
  }) async {
    final n =
        await (_db.update(_db.installmentTable)
              ..where((i) => i.id.equals(installmentId)))
            .write(InstallmentTableCompanion(paidManuallyOn: Value(paidOn)));
    if (n != 1) throw const DomainException('La cuota no existe.');
  }

  @override
  Future<int> generateDueFees(LocalDate today) => _db.transaction(() async {
    // Se leen dentro de la transacción: si dos llamadas coinciden, la segunda
    // ve la fecha ya avanzada por la primera y no duplica cargos.
    final cards = await _db
        .customSelect(
          'SELECT d.account_id, d.statement_day, d.fee_amount, '
          '  d.fee_frequency, d.fee_next_date, a.currency_code '
          'FROM card_details d JOIN accounts a ON a.id = d.account_id '
          'WHERE d.fee_amount IS NOT NULL AND a.archived_at IS NULL '
          '  AND d.fee_next_date <= ?',
          variables: [Variable.withString(today.toIso())],
        )
        .get();
    if (cards.isEmpty) return 0;

    final categoryId = await chargeCategoryId(_db, DefaultCategories.cardFee);
    var generated = 0;
    for (final c in cards) {
      final cardId = c.read<String>('account_id');
      final fee = HandlingFee(
        amount: Money(
          c.read<int>('fee_amount'),
          c.read<String>('currency_code'),
        ),
        frequency: FeeFrequency.values.byName(c.read<String>('fee_frequency')),
        nextChargeDate: LocalDate.parse(c.read<String>('fee_next_date')),
      );
      final (:due, :next) = CardRules.dueFees(
        fee,
        c.read<int>('statement_day'),
        today,
      );
      for (final date in due) {
        await _ledger.record(
          CardFeeDraft(
            date: date,
            amount: fee.amount,
            cardId: cardId,
            categoryId: categoryId,
            description: DefaultCategories.cardFee,
          ),
        );
        generated++;
      }
      await (_db.update(_db.cardDetailsTable)
            ..where((d) => d.accountId.equals(cardId)))
          .write(CardDetailsTableCompanion(feeNextDate: Value(next)));
    }
    return generated;
  });

  Future<void> _checkUniqueName(String name, {String? exceptId}) =>
      checkUniqueAccountName(_db, name, exceptId: exceptId);
}

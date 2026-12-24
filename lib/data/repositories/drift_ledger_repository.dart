import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/accounts/debit_card.dart';
import '../../domain/cards/card_cycle.dart';
import '../../domain/cards/installment_schedule.dart';
import '../../domain/cards/installment_terms.dart';
import '../../domain/categories/category.dart';
import '../../domain/errors.dart';
import '../../domain/ledger/ledger_rules.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/loans/loan_payment_kind.dart';
import '../../domain/recurring/recurring.dart';
import '../database/app_database.dart';
import 'drift_rates_repository.dart';
import 'funds_guard.dart';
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
/// 2. pasa por `LedgerRules`, que valida y genera las partidas;
/// 3. no deja en negativo una cuenta de dinero disponible (`guardFunds`).
/// Cuentas y categorías para validar con `LedgerRules`.
/// Lo que define un plan de cuotas.
typedef _PlanSpec = ({
  String cardId,
  Money amount,
  LocalDate date,
  int installments,
  InstallmentTerms? terms,
});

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
        '  t.recurring_rule_id, t.debit_card_id, t.refund_of_id, t.fee_of_id, '
        '  rr.is_savings, '
        '  t.original_amount, t.original_currency, t.exchange_rate, '
        '  t.gmf_amount, '
        '  ip.interest_rate, ip.interest_basis, ip.interest_from, '
        '  ip.note AS plan_note, '
        '  lp.loan_id, lp.interest AS loan_interest, '
        '  lp.insurance AS loan_insurance, lp.kind AS loan_kind, '
        '  lp.new_installment AS loan_new_installment, '
        '  (SELECT SUM(re.amount) FROM transactions r '
        '   JOIN entries re ON re.transaction_id = r.id '
        '   WHERE r.refund_of_id = t.id AND r.deleted_at IS NULL) AS refunded, '
        '  d.name AS debit_card_name, d.last_digits AS debit_card_digits, '
        '  c.name AS category_name, c.emoji AS category_emoji, '
        '  e.account_id, a.name AS account_name, a.kind AS account_kind, '
        '  e.amount, e.currency_code, '
        '  (SELECT COUNT(*) FROM installment_plans p '
        '   JOIN installments i ON i.plan_id = p.id '
        '   WHERE p.transaction_id = t.id) AS installment_count, '
        '  (SELECT COUNT(*) FROM attachments f '
        '   WHERE f.transaction_id = t.id) AS attachment_count '
        'FROM transactions t '
        'JOIN entries e ON e.transaction_id = t.id '
        'JOIN accounts a ON a.id = e.account_id '
        'LEFT JOIN categories c ON c.id = t.category_id '
        'LEFT JOIN debit_cards d ON d.id = t.debit_card_id '
        'LEFT JOIN installment_plans ip ON ip.transaction_id = t.id '
        'LEFT JOIN loan_payments lp ON lp.transaction_id = t.id '
        'LEFT JOIN recurring_rules rr ON rr.id = t.recurring_rule_id '
        'WHERE t.deleted_at IS NULL '
        'ORDER BY t.date DESC, t.created_at DESC, t.id DESC, e.amount ASC',
        readsFrom: {
          _db.transactionTable,
          _db.entryTable,
          _db.accountTable,
          _db.categoryTable,
          _db.installmentPlanTable,
          _db.installmentTable,
          _db.loanPaymentTable,
          _db.debitCardTable,
          _db.sharedExpensePartTable,
          _db.personTable,
          _db.attachmentTable,
          _db.recurringRuleTable,
        },
      )
      .watch()
      .asyncMap((rows) async => _group(rows, await _sharedParts()));

  /// Partes de los gastos compartidos, por operación (o solo de [txId]).
  Future<Map<String, List<SharedPart>>> _sharedParts([String? txId]) async {
    final rows = await _db
        .customSelect(
          'SELECT sp.transaction_id, sp.person_id, p.name AS person_name, '
          '  sp.share, sp.debt_account_id, sp.is_payer, '
          '  (SELECT e.currency_code FROM entries e '
          '   WHERE e.transaction_id = sp.transaction_id LIMIT 1) '
          '  AS currency_code '
          'FROM shared_expense_parts sp '
          'LEFT JOIN people p ON p.id = sp.person_id '
          '${txId == null ? '' : 'WHERE sp.transaction_id = ? '}'
          'ORDER BY sp.sort_order',
          variables: [if (txId != null) Variable.withString(txId)],
        )
        .get();
    final result = <String, List<SharedPart>>{};
    for (final r in rows) {
      result
          .putIfAbsent(r.read<String>('transaction_id'), () => [])
          .add(
            SharedPart(
              personId: r.readNullable<String>('person_id'),
              personName: r.readNullable<String>('person_name'),
              share: Money(
                r.read<int>('share'),
                r.read<String>('currency_code'),
              ),
              debtId: r.readNullable<String>('debt_account_id'),
              isPayer: r.read<bool>('is_payer'),
            ),
          );
    }
    return result;
  }

  /// Agrupa las filas (una por partida) en operaciones, conservando el orden.
  static List<TransactionView> _group(
    List<QueryRow> rows,
    Map<String, List<SharedPart>> sharedParts,
  ) {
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
            terms: switch (r.readNullable<int>('interest_from')) {
              null => null,
              final from => installmentTerms(
                rate: r.readNullable<int>('interest_rate'),
                basis: r.readNullable<String>('interest_basis'),
                from: from,
                note: r.readNullable<String>('plan_note'),
              ),
            },
            original: originalMoney(
              r.readNullable<int>('original_amount'),
              r.readNullable<String>('original_currency'),
            ),
            exchangeMicros: r.readNullable<int>('exchange_rate'),
            gmf: switch (r.readNullable<int>('gmf_amount')) {
              null => null,
              final minor => Money(minor, r.read<String>('currency_code')),
            },
            attachmentCount: r.read<int>('attachment_count'),
            recurringRuleId: r.readNullable<String>('recurring_rule_id'),
            refundOfId: r.readNullable<String>('refund_of_id'),
            feeOfId: r.readNullable<String>('fee_of_id'),
            isSavings: r.readNullable<bool>('is_savings') ?? false,
            sharedParts: sharedParts[id],
            loanSplit: switch (r.readNullable<String>('loan_id')) {
              null => null,
              final loanId => (
                loanId: loanId,
                kind: LoanPaymentKind.values.byName(
                  r.read<String>('loan_kind'),
                ),
                newInstallment: switch (r.readNullable<int>(
                  'loan_new_installment',
                )) {
                  null => null,
                  final minor => Money(minor, r.read<String>('currency_code')),
                },
                interest: Money(
                  r.read<int>('loan_interest'),
                  r.read<String>('currency_code'),
                ),
                insurance: Money(
                  r.read<int>('loan_insurance'),
                  r.read<String>('currency_code'),
                ),
              ),
            },
            refunded: switch (r.readNullable<int>('refunded')) {
              null => null,
              final minor => Money(minor, r.read<String>('currency_code')),
            },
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
          isPersonDebt: AccountKind.values
              .byName(r.read<String>('account_kind'))
              .isPersonDebt,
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
      guardFunds(_db, () => _insert(draft), debitCardId: draft.debitCardId);

  /// Registra todos los borradores en UNA transacción: si uno falla, no se
  /// registra ninguno. Se usa para importar archivos.
  Future<void> recordAll(
    List<TransactionDraft> drafts, {
    String? importBatchId,
  }) => guardFunds(_db, () async {
    // Cuentas y categorías no cambian durante la importación: se leen una vez.
    final context = await _loadContext();
    for (final draft in drafts) {
      await _insert(draft, importBatchId: importBatchId, context: context);
    }
  });

  Future<String> _insert(
    TransactionDraft input, {
    String? importBatchId,
    _RulesContext? context,
  }) async {
    final draft = input is SharedExpenseDraft
        ? await _prepareShared(input)
        : input;
    final (:entries, :categoryId) = await _validate(draft, context: context);
    final id = newId();
    await _db
        .into(_db.transactionTable)
        .insert(
          TransactionTableCompanion.insert(
            id: id,
            type: draft.type,
            date: draft.date,
            description: Value(cleanOptional(draft.description)),
            categoryId: Value(categoryId),
            debitCardId: Value(draft.debitCardId),
            importBatchId: Value(importBatchId),
            refundOfId: Value(_refundOf(draft)),
            originalAmount: Value(draft.exchange?.original.minor),
            originalCurrency: Value(draft.exchange?.original.currencyCode),
            exchangeRate: Value(draft.exchange?.rate.micros),
            gmfAmount: Value(draft.gmf?.minor),
          ),
        );
    await _insertEntries(id, entries);
    await _rememberRates(draft);
    if (_planOf(draft) case final plan?) await _createPlan(id, plan);
    if (draft is SharedExpenseDraft) await _writeParts(id, draft);
    if (draft is LoanPaymentDraft) await _writeLoanSplit(id, draft);
    await _checkDebtBalances(entries.map((e) => e.accountId));
    return id;
  }

  /// Crea (o actualiza) las deudas internas de un gasto compartido: "me
  /// debe" por cada persona si pagué yo, o "le debo" a quien pagó. Su
  /// descripción y fecha siguen a las del gasto.
  Future<SharedExpenseDraft> _prepareShared(SharedExpenseDraft d) async {
    final raw = (d.description ?? '').trim();
    final name = raw.isEmpty
        ? TransactionType.sharedExpense.label
        : raw.length > 60
        ? raw.substring(0, 60)
        : raw;
    final code = d.amount.currencyCode;

    Future<String> ensure(String? id, String personId, AccountKind kind) async {
      final existing = id == null
          ? null
          : await (_db.select(
              _db.accountTable,
            )..where((a) => a.id.equals(id))).getSingleOrNull();
      if (existing != null &&
          existing.kind == kind &&
          existing.currencyCode == code) {
        final now = DateTime.now();
        await (_db.update(
          _db.accountTable,
        )..where((a) => a.id.equals(existing.id))).write(
          AccountTableCompanion(
            name: Value(name),
            openingDate: Value(d.date),
            updatedAt: Value(now),
          ),
        );
        await (_db.update(
          _db.debtDetailsTable,
        )..where((x) => x.accountId.equals(existing.id))).write(
          DebtDetailsTableCompanion(
            personId: Value(personId),
            updatedAt: Value(now),
          ),
        );
        return existing.id;
      }
      final newDebt = newId();
      await _db
          .into(_db.accountTable)
          .insert(
            AccountTableCompanion.insert(
              id: newDebt,
              name: name,
              kind: kind,
              currencyCode: code,
              openingDate: d.date,
            ),
          );
      await _db
          .into(_db.debtDetailsTable)
          .insert(
            DebtDetailsTableCompanion.insert(
              accountId: newDebt,
              personId: personId,
            ),
          );
      return newDebt;
    }

    if (d.paidByMe) {
      return d.copyWith(
        parts: [
          for (final p in d.parts)
            p.isMine
                ? p.copyWith(isPayer: true)
                : SharedPart(
                    personId: p.personId,
                    personName: p.personName,
                    share: p.share,
                    debtId: await ensure(
                      p.debtId,
                      p.personId!,
                      AccountKind.personReceivable,
                    ),
                  ),
        ],
      );
    }
    final payer = d.payerPersonId;
    if (payer == null) return d;
    return d.copyWith(
      payerDebtId: await ensure(
        d.payerDebtId,
        payer,
        AccountKind.personPayable,
      ),
      parts: [
        for (final p in d.parts)
          SharedPart(
            personId: p.personId,
            personName: p.personName,
            share: p.share,
            isPayer: p.personId == payer,
          ),
      ],
    );
  }

  Future<void> _writeParts(String txId, SharedExpenseDraft d) async {
    await (_db.delete(
      _db.sharedExpensePartTable,
    )..where((p) => p.transactionId.equals(txId))).go();
    await _db.batch((b) {
      b.insertAll(_db.sharedExpensePartTable, [
        for (final (i, p) in d.parts.indexed)
          SharedExpensePartTableCompanion.insert(
            id: newId(),
            transactionId: txId,
            personId: Value(p.personId),
            share: p.share.minor,
            debtAccountId: Value(p.debtId),
            isPayer: Value(p.isPayer),
            sortOrder: Value(i),
          ),
      ]);
    });
  }

  /// Guarda las tasas usadas en el historial. Al editar, solo las que
  /// cambiaron: corregir la fecha de un movimiento viejo no debe traer de
  /// vuelta una tasa que el usuario borró.
  Future<void> _rememberRates(
    TransactionDraft draft, {
    TransactionDraft? previous,
  }) async {
    final rates = DriftRatesRepository(_db);
    if (draft.exchange?.rate case final rate?
        when rate != previous?.exchange?.rate) {
      await rates.saveExchangeRate(rate);
    }
    if (draft
        case ExpenseDraft(
          installments: > 1,
          terms: InstallmentTerms(rate: final rate?, :final note),
        )
        when previous is! ExpenseDraft || previous.terms != draft.terms) {
      await rates.saveInterestRate(rate, note: note);
    }
  }

  /// Préstamo del banco al que pertenece el movimiento.
  static String? _loanOf(TransactionDraft draft) => switch (draft) {
    BankLoanDraft(:final loanId) || LoanPaymentDraft(:final loanId) => loanId,
    _ => null,
  };

  Future<void> _writeLoanSplit(String txId, LoanPaymentDraft d) => _db
      .into(_db.loanPaymentTable)
      .insertOnConflictUpdate(
        LoanPaymentTableCompanion.insert(
          transactionId: txId,
          loanId: d.loanId,
          interest: d.interest.minor,
          insurance: Value(d.insurance.minor),
          kind: Value(d.kind),
          newInstallment: Value(d.newInstallment?.minor),
        ),
      );

  static String? _refundOf(TransactionDraft draft) => switch (draft) {
    RefundDraft(:final originalId) => originalId,
    _ => null,
  };

  @override
  Future<void> update(String id, TransactionDraft input) => guardFunds(
    _db,
    debitCardId: input.debitCardId,
    () async {
      final previous = await _currentDraft(id);
      if ((previous is SharedExpenseDraft) != (input is SharedExpenseDraft)) {
        throw const DomainException(
          'Un gasto compartido no puede cambiar de tipo. Elimínalo y '
          'regístralo de nuevo.',
        );
      }
      if (_loanOf(previous) != _loanOf(input) ||
          (_loanOf(input) != null && previous.type != input.type)) {
        throw const DomainException(
          'Un movimiento de un préstamo no puede cambiar de préstamo ni de '
          'tipo. Elimínalo y regístralo de nuevo.',
        );
      }
      final draft = input is SharedExpenseDraft
          ? await _prepareShared(input)
          : input;
      if (previous is RefundDraft &&
          (draft is! RefundDraft || draft.originalId != previous.originalId)) {
        throw const DomainException(
          'Una devolución no puede cambiar de gasto ni de tipo. Elimínala y '
          'registra la correcta.',
        );
      }
      final (:entries, :categoryId) = await _validate(
        draft,
        previous: previous,
        editingId: id,
      );
      await _checkRefundedOriginal(id, draft);
      await (_db.update(
        _db.transactionTable,
      )..where((t) => t.id.equals(id))).write(
        TransactionTableCompanion(
          type: Value(draft.type),
          date: Value(draft.date),
          description: Value(cleanOptional(draft.description)),
          categoryId: Value(categoryId),
          debitCardId: Value(draft.debitCardId),
          originalAmount: Value(draft.exchange?.original.minor),
          originalCurrency: Value(draft.exchange?.original.currencyCode),
          exchangeRate: Value(draft.exchange?.rate.micros),
          // Se reemplaza, nunca se suma al anterior: editar no lo duplica.
          gmfAmount: Value(draft.gmf?.minor),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await _rememberRates(draft, previous: previous);
      // Las partidas se reemplazan completas: así un cambio de importe,
      // cuenta o tipo nunca deja restos de la versión anterior.
      await (_db.delete(
        _db.entryTable,
      )..where((e) => e.transactionId.equals(id))).go();
      await _insertEntries(id, entries);
      await _syncPlan(id, previous, draft);
      await _syncPaymentLinks(id, previous, draft);
      if (draft is SharedExpenseDraft) await _writeParts(id, draft);
      if (draft is LoanPaymentDraft) await _writeLoanSplit(id, draft);
      await _checkDebtBalances({
        ...LedgerRules.accountsOf(previous),
        ...entries.map((e) => e.accountId),
      });
    },
  );

  /// Un gasto con devoluciones: el importe no baja de lo devuelto, no cambia
  /// de tipo y no pasa a ser posterior a sus devoluciones.
  Future<void> _checkRefundedOriginal(String id, TransactionDraft draft) async {
    final row = await _db
        .customSelect(
          'SELECT SUM(re.amount) AS refunded, MIN(r.date) AS first_date '
          'FROM transactions r JOIN entries re ON re.transaction_id = r.id '
          'WHERE r.refund_of_id = ? AND r.deleted_at IS NULL',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    final refunded = row.readNullable<int>('refunded');
    if (refunded == null) return;
    LedgerRules.checkRefundedOriginal(
      draft,
      refunded: Money(refunded, draft.amount.currencyCode),
      firstRefundDate: LocalDate.parse(row.read<String>('first_date')),
    );
  }

  /// Ninguna deuda con una persona puede cambiar de sentido: "me deben" no
  /// baja de cero y "debo" tampoco (pagar de más se rechaza). Un préstamo
  /// del banco, igual.
  Future<void> _checkDebtBalances(Iterable<String> accountIds) async {
    final ids = accountIds.toSet().toList();
    if (ids.isEmpty) return;
    final placeholders = List.filled(ids.length, '?').join(', ');
    final rows = await _db
        .customSelect(
          'SELECT a.name, a.kind, a.currency_code, a.opening_balance + '
          '  COALESCE((SELECT SUM(e.amount) FROM entries e '
          '   JOIN transactions t ON t.id = e.transaction_id '
          '   WHERE e.account_id = a.id AND t.deleted_at IS NULL), 0) '
          '  AS balance '
          'FROM accounts a WHERE a.id IN ($placeholders) '
          'AND a.kind IN (?, ?, ?)',
          variables: [
            for (final id in ids) Variable.withString(id),
            Variable.withString(AccountKind.personReceivable.name),
            Variable.withString(AccountKind.personPayable.name),
            Variable.withString(AccountKind.bankLoan.name),
          ],
        )
        .get();
    for (final r in rows) {
      LedgerRules.checkDebtBalance(
        name: r.read<String>('name'),
        kind: AccountKind.values.byName(r.read<String>('kind')),
        balance: Money(r.read<int>('balance'), r.read<String>('currency_code')),
      );
    }
  }

  /// El plan de cuotas que pide [draft]: una compra con tarjeta a más de
  /// una cuota, o un avance (siempre, también a una cuota, D100).
  static _PlanSpec? _planOf(TransactionDraft draft) => switch (draft) {
    ExpenseDraft(installments: > 1) => (
      cardId: draft.accountId,
      amount: draft.amount,
      date: draft.date,
      installments: draft.installments,
      terms: draft.terms,
    ),
    CashAdvanceDraft() => (
      cardId: draft.cardId,
      amount: draft.amount,
      date: draft.date,
      installments: draft.installments,
      terms: draft.terms,
    ),
    _ => null,
  };

  /// Mantiene el plan de cuotas coherente con la compra o el avance editado.
  Future<void> _syncPlan(
    String id,
    TransactionDraft previous,
    TransactionDraft draft,
  ) async {
    final before = _planOf(previous);
    final after = _planOf(draft);
    final scheduleUnchanged =
        before != null &&
        after != null &&
        previous.type == draft.type &&
        before.cardId == after.cardId &&
        before.amount == after.amount &&
        before.date == after.date &&
        before.installments == after.installments;
    if (scheduleUnchanged) {
      // Los intereses y la nota no cambian el calendario: se pueden corregir
      // aunque ya haya cuotas pagadas.
      if (before.terms != after.terms) {
        await (_db.update(
          _db.installmentPlanTable,
        )..where((p) => p.transactionId.equals(id))).write(
          const InstallmentPlanTableCompanion().withTerms(after.terms),
        );
      }
      return;
    }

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
        throw DomainException(
          previous is CashAdvanceDraft
              ? 'Este avance ya tiene cuotas pagadas: no se puede cambiar el '
                    'importe, la fecha ni el número de cuotas. Sí puedes '
                    'cambiar la descripción y los intereses.'
              : 'Esta compra ya tiene cuotas pagadas: no se puede cambiar el '
                    'importe, la tarjeta, la fecha ni el número de cuotas. Sí '
                    'puedes cambiar la descripción y la categoría.',
        );
      }
      await (_db.delete(
        _db.installmentPlanTable,
      )..where((p) => p.id.equals(plan.id))).go();
    }
    if (after != null) {
      // El calendario se rehace, pero sigue siendo la misma compra.
      await _createPlan(id, after, priority: plan?.priority);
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

  Future<void> _createPlan(
    String transactionId,
    _PlanSpec draft, {
    RecurringPriority? priority,
  }) async {
    final details = await (_db.select(
      _db.cardDetailsTable,
    )..where((d) => d.accountId.equals(draft.cardId))).getSingleOrNull();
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
            transactionId: Value(transactionId),
            cardId: draft.cardId,
            priority: Value.absentIfNull(priority),
          ).withTerms(draft.terms),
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
  Future<void> delete(String id) => guardFunds(_db, () async {
    final refunds = await _db
        .customSelect(
          'SELECT COUNT(*) AS n FROM transactions '
          'WHERE refund_of_id = ? AND deleted_at IS NULL',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    if (refunds.read<int>('n') > 0) {
      throw const DomainException(
        'Este gasto tiene devoluciones registradas. Elimínalas primero.',
      );
    }
    final disbursement = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM loan_details '
          'WHERE disbursement_id = ?) AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    if (disbursement.read<bool>('used')) {
      throw const DomainException(
        'Este movimiento es el dinero de un préstamo. Si lo registraste por '
        'error, elimina el préstamo desde su pantalla.',
      );
    }
    final now = DateTime.now();
    await _setDeleted(id, now);
    // La comisión de un avance se va con él (D100).
    final fees = await _feesOf(id);
    for (final fee in fees) {
      await _setDeleted(fee, now);
    }
    await _checkDebtBalances({
      ...await _accountsOfTransaction(id),
      for (final fee in fees) ...await _accountsOfTransaction(fee),
    });
  });

  /// Comisiones ligadas a un avance: las vigentes, o las que se eliminaron
  /// en el momento [deletedAt] (junto con el avance).
  Future<List<String>> _feesOf(String id, {DateTime? deletedAt}) async => [
    for (final r
        in await (_db.select(_db.transactionTable)..where(
              (t) =>
                  t.feeOfId.equals(id) &
                  (deletedAt == null
                      ? t.deletedAt.isNull()
                      : t.deletedAt.equals(deletedAt)),
            ))
            .get())
      r.id,
  ];

  /// Restaura un movimiento eliminado. Se vuelve a validar como si se
  /// registrara de nuevo: p. ej., una devolución no puede superar lo que
  /// queda por devolver ni volver sin su gasto.
  @override
  Future<void> undoDelete(String id) => guardFunds(_db, () async {
    final row = await (_db.select(
      _db.transactionTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    await _setDeleted(id, null);
    // Solo las comisiones que se fueron con el avance, no las que se
    // eliminaron antes por su cuenta.
    if (row?.deletedAt case final at?) {
      for (final fee in await _feesOf(id, deletedAt: at)) {
        await _setDeleted(fee, null);
      }
    }
    final draft = await _currentDraft(id);
    if (draft is RefundDraft || draft is DebtPaymentDraft) {
      await _validate(draft, previous: draft, editingId: id);
    }
    await _checkDebtBalances(await _accountsOfTransaction(id));
  });

  Future<List<String>> _accountsOfTransaction(String id) async => [
    for (final e in await (_db.select(
      _db.entryTable,
    )..where((e) => e.transactionId.equals(id))).get())
      e.accountId,
  ];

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

  /// Valida [draft] y devuelve sus partidas y la categoría a guardar (una
  /// devolución hereda la del gasto). [editingId] es la operación que se
  /// edita: no cuenta como "ya devuelto" ni como pago ya hecho.
  Future<({List<Entry> entries, String? categoryId})> _validate(
    TransactionDraft draft, {
    TransactionDraft? previous,
    _RulesContext? context,
    String? editingId,
  }) async {
    final (:accounts, :categories) = context ?? await _loadContext();
    final debitCards = <String, DebitCard>{
      if (draft.debitCardId case final id?)
        for (final r in await (_db.select(
          _db.debitCardTable,
        )..where((c) => c.id.equals(id))).get())
          r.id: r.toDomain(),
    };
    final refundTarget = switch (draft) {
      RefundDraft(:final originalId) => await _refundTarget(
        originalId,
        exceptId: editingId,
      ),
      _ => null,
    };
    final debtPending = switch (draft) {
      DebtPaymentDraft(:final debtId) => await _debtPending(
        debtId,
        exceptId: editingId,
      ),
      _ => null,
    };
    final entries = LedgerRules.buildEntries(
      draft,
      accounts: accounts,
      categories: categories,
      debitCards: debitCards,
      previous: previous,
      refundTarget: refundTarget,
      debtPending: debtPending,
    );
    return (
      entries: entries,
      categoryId: refundTarget?.categoryId ?? LedgerRules.categoryOf(draft),
    );
  }

  /// El gasto que se devuelve, con lo devuelto en otras devoluciones.
  Future<RefundTarget?> _refundTarget(
    String originalId, {
    String? exceptId,
  }) async {
    final row = await _db
        .customSelect(
          'SELECT t.type, t.date, t.category_id, t.deleted_at, '
          '  (SELECT SUM(e.amount) FROM entries e '
          '   WHERE e.transaction_id = t.id) AS effect, '
          '  (SELECT e.currency_code FROM entries e '
          '   WHERE e.transaction_id = t.id LIMIT 1) AS currency_code, '
          '  COALESCE((SELECT SUM(re.amount) FROM transactions r '
          '   JOIN entries re ON re.transaction_id = r.id '
          '   WHERE r.refund_of_id = t.id AND r.deleted_at IS NULL '
          '   AND r.id <> ?2), 0) AS refunded '
          'FROM transactions t WHERE t.id = ?1',
          variables: [
            Variable.withString(originalId),
            Variable.withString(exceptId ?? ''),
          ],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final currency = row.read<String>('currency_code');
    return RefundTarget(
      id: originalId,
      type: TransactionType.values.byName(row.read<String>('type')),
      amount: Money(-row.read<int>('effect'), currency),
      date: LocalDate.parse(row.read<String>('date')),
      categoryId: row.readNullable<String>('category_id'),
      alreadyRefunded: Money(row.read<int>('refunded'), currency),
      isDeleted: row.readNullable<String>('deleted_at') != null,
    );
  }

  /// Lo pendiente de una deuda con una persona, sin contar [exceptId].
  Future<Money?> _debtPending(String debtId, {String? exceptId}) async {
    final row = await _db
        .customSelect(
          'SELECT a.kind, a.currency_code, a.opening_balance + '
          '  COALESCE((SELECT SUM(e.amount) FROM entries e '
          '   JOIN transactions t ON t.id = e.transaction_id '
          '   WHERE e.account_id = a.id AND t.deleted_at IS NULL '
          '   AND t.id <> ?2), 0) AS balance '
          'FROM accounts a WHERE a.id = ?1',
          variables: [
            Variable.withString(debtId),
            Variable.withString(exceptId ?? ''),
          ],
        )
        .getSingleOrNull();
    if (row == null) return null;
    final kind = AccountKind.values.byName(row.read<String>('kind'));
    if (!kind.isPersonDebt) return null;
    final balance = Money(
      row.read<int>('balance'),
      row.read<String>('currency_code'),
    );
    return kind == AccountKind.personReceivable ? balance : -balance;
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
    final entries = await (_db.select(_db.entryTable).join([
      innerJoin(
        _db.accountTable,
        _db.accountTable.id.equalsExp(_db.entryTable.accountId),
      ),
    ])..where(_db.entryTable.transactionId.equals(id))).get();
    final count = await _db
        .customSelect(
          'SELECT COUNT(*) AS n FROM installment_plans p '
          'JOIN installments i ON i.plan_id = p.id WHERE p.transaction_id = ?',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    final plan = await (_db.select(
      _db.installmentPlanTable,
    )..where((p) => p.transactionId.equals(id))).getSingleOrNull();
    final loan = await (_db.select(
      _db.loanPaymentTable,
    )..where((p) => p.transactionId.equals(id))).getSingleOrNull();
    final currency = entries.first.readTable(_db.entryTable).currencyCode;
    final rule = switch (tx.recurringRuleId) {
      null => null,
      final ruleId => await (_db.select(
        _db.recurringRuleTable,
      )..where((r) => r.id.equals(ruleId))).getSingleOrNull(),
    };
    return TransactionView(
      id: tx.id,
      isSavings: rule?.isSavings ?? false,
      type: tx.type,
      date: tx.date,
      description: tx.description,
      categoryId: tx.categoryId,
      debitCardId: tx.debitCardId,
      refundOfId: tx.refundOfId,
      sharedParts: (await _sharedParts(id))[id],
      loanSplit: loan == null
          ? null
          : (
              loanId: loan.loanId,
              kind: loan.kind,
              newInstallment: switch (loan.newInstallment) {
                null => null,
                final minor => Money(minor, currency),
              },
              interest: Money(loan.interest, currency),
              insurance: Money(loan.insurance, currency),
            ),
      installmentCount: _countOrNull(count.read<int>('n')),
      terms: plan?.terms,
      original: originalMoney(tx.originalAmount, tx.originalCurrency),
      exchangeMicros: tx.exchangeRate,
      gmf: switch (tx.gmfAmount) {
        null => null,
        final minor => Money(minor, currency),
      },
      lines: [
        for (final row in entries)
          () {
            final e = row.readTable(_db.entryTable);
            final kind = row.readTable(_db.accountTable).kind;
            return TransactionLine(
              accountId: e.accountId,
              accountName: '',
              amount: Money(e.amount, e.currencyCode),
              isCreditCard: kind == AccountKind.creditCard,
              isPersonDebt: kind.isPersonDebt,
            );
          }(),
      ],
    ).toDraft();
  }
}

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/ledger/transaction_filter.dart';
import 'package:finanzas_app/domain/reconciliation/reconciliation.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');

final today = LocalDate(2026, 11, 26);

Account account(String id, AccountKind kind, {String currency = 'COP'}) =>
    Account(
      id: id,
      name: id,
      kind: kind,
      currencyCode: currency,
      openingBalance: Money.zero(currency),
      openingDate: today,
    );

final accounts = {
  for (final a in [
    account('banco', AccountKind.bank),
    account('visa', AccountKind.creditCard),
    account('usd', AccountKind.bank, currency: 'USD'),
    account('juan', AccountKind.personReceivable),
  ])
    a.id: a,
};

const food = Category(
  id: 'food',
  name: 'Alimentación',
  kind: CategoryKind.expense,
  emoji: '🍽️',
);

/// Compra de $200.000 el 20-nov, con [refunded] ya devuelto.
RefundTarget purchase({
  int refunded = 0,
  TransactionType type = TransactionType.expense,
  bool deleted = false,
}) => RefundTarget(
  id: 'compra',
  type: type,
  amount: cop(200000),
  date: LocalDate(2026, 11, 20),
  alreadyRefunded: cop(refunded),
  categoryId: food.id,
  isDeleted: deleted,
);

List<Entry> build(TransactionDraft d, {RefundTarget? target}) =>
    LedgerRules.buildEntries(
      d,
      accounts: accounts,
      categories: {food.id: food},
      refundTarget: target,
    );

RefundDraft refund(int amount, {String to = 'visa', LocalDate? date}) =>
    RefundDraft(
      date: date ?? today,
      amount: cop(amount),
      originalId: 'compra',
      accountId: to,
    );

TransactionView view(
  TransactionType type,
  List<(String, int)> lines, {
  String? category,
  LocalDate? date,
}) => TransactionView(
  id: '$type${lines.first.$2}',
  type: type,
  date: date ?? today,
  categoryId: category,
  lines: [
    for (final (id, amount) in lines)
      TransactionLine(accountId: id, accountName: id, amount: cop(amount)),
  ],
);

void main() {
  group('Devoluciones (punto 21)', () {
    test('devolución a la tarjeta: reduce la deuda, no es un ingreso', () {
      final entries = build(refund(50000), target: purchase());
      expect(entries.single.accountId, 'visa');
      expect(entries.single.amount, cop(50000));
    });

    test('parcial y total: nunca más de lo que queda por devolver', () {
      expect(build(refund(200000), target: purchase()), hasLength(1));
      expect(
        build(refund(150000), target: purchase(refunded: 50000)),
        hasLength(1),
      );
      expect(
        () => build(refund(150001), target: purchase(refunded: 50000)),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'message',
            contains(r'$150.000'),
          ),
        ),
      );
      expect(
        () => build(refund(1), target: purchase(refunded: 200000)),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'message',
            contains('por completo'),
          ),
        ),
      );
    });

    test('solo de gastos y cargos de tarjeta, existentes', () {
      expect(
        build(refund(1000), target: purchase(type: TransactionType.cardFee)),
        hasLength(1),
      );
      for (final type in [
        TransactionType.income,
        TransactionType.transfer,
        TransactionType.refund,
      ]) {
        expect(
          () => build(refund(1000), target: purchase(type: type)),
          throwsA(isA<DomainException>()),
          reason: '$type',
        );
      }
      expect(
        () => build(refund(1000), target: purchase(deleted: true)),
        throwsA(isA<DomainException>()),
      );
      expect(() => build(refund(1000)), throwsA(isA<DomainException>()));
    });

    test('no antes del gasto, a una cuenta propia y en su moneda', () {
      expect(
        () => build(
          refund(1000, date: LocalDate(2026, 11, 19)),
          target: purchase(),
        ),
        throwsA(isA<DomainException>()),
      );
      expect(
        build(refund(1000, date: LocalDate(2026, 11, 20)), target: purchase()),
        hasLength(1),
      );
      expect(
        () => build(refund(1000, to: 'juan'), target: purchase()),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => build(
          RefundDraft(
            date: today,
            amount: Money.major(10, 'USD'),
            originalId: 'compra',
            accountId: 'usd',
          ),
          target: purchase(),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('editar un gasto con devoluciones', () {
      final draft = ExpenseDraft(
        date: LocalDate(2026, 11, 20),
        amount: cop(200000),
        accountId: 'visa',
        categoryId: food.id,
      );
      void check(TransactionDraft d) => LedgerRules.checkRefundedOriginal(
        d,
        refunded: cop(80000),
        firstRefundDate: LocalDate(2026, 11, 22),
      );
      check(draft);
      check(draft.withChanges(amount: cop(80000)));
      check(draft.withChanges(date: LocalDate(2026, 11, 22)));
      expect(
        () => check(draft.withChanges(amount: cop(79999))),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => check(draft.withChanges(date: LocalDate(2026, 11, 23))),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => check(draft.withType(TransactionType.income, categoryId: 'x')),
        throwsA(isA<DomainException>()),
      );
    });

    test(
      'reduce el gasto del mes y el presupuesto, en el mes en que llega',
      () {
        final nov = YearMonth(2026, 11);
        final txs = [
          view(TransactionType.expense, [('visa', -200000)], category: food.id),
          view(TransactionType.refund, [('visa', 50000)], category: food.id),
          view(
            TransactionType.refund,
            [('visa', 30000)],
            category: food.id,
            date: LocalDate(2026, 12, 2),
          ),
        ];
        expect(
          BudgetRules.spent(
            txs,
            categoryId: food.id,
            currencyCode: 'COP',
            month: nov,
          ),
          cop(150000),
        );
        final summary = TransactionSummary.of(txs.take(2)).single;
        expect(summary.income, cop(0));
        expect(summary.expense, cop(150000));
      },
    );

    test('se muestra como devuelta a la cuenta, y vuelve a su borrador', () {
      final tx = TransactionView(
        id: 'r',
        type: TransactionType.refund,
        date: today,
        refundOfId: 'compra',
        lines: [
          TransactionLine(
            accountId: 'visa',
            accountName: 'Visa',
            amount: cop(50000),
            isCreditCard: true,
          ),
        ],
      );
      expect(tx.amount, cop(50000));
      expect(tx.moneyTrail, 'Devuelto a Visa');
      final draft = tx.toDraft() as RefundDraft;
      expect(draft.originalId, 'compra');
      expect(draft.accountId, 'visa');
    });
  });

  group('Conciliación y ajustes (punto 26)', () {
    final banco = accounts['banco']!;
    final visa = accounts['visa']!;

    test(r'app $900.000, banco $850.000 → ajuste de −$50.000 con motivo', () {
      final draft = ReconciliationRules.adjustmentFor(
        account: banco,
        date: today,
        appBalance: cop(900000),
        realBalance: cop(850000),
        reason: 'Comisión no registrada',
      )!;
      expect(draft.increase, isFalse);
      expect(draft.amount, cop(50000));
      final entries = build(draft);
      expect(entries.single.amount, cop(-50000));
      expect(draft.description, 'Comisión no registrada');
    });

    test('si cuadra no hay ajuste; si no cuadra el motivo es obligatorio', () {
      expect(
        ReconciliationRules.adjustmentFor(
          account: banco,
          date: today,
          appBalance: cop(900000),
          realBalance: cop(900000),
        ),
        isNull,
      );
      expect(
        () => ReconciliationRules.adjustmentFor(
          account: banco,
          date: today,
          appBalance: cop(900000),
          realBalance: cop(950000),
          reason: '  ',
        ),
        throwsA(isA<DomainException>()),
      );
      // También al registrar el ajuste directamente.
      expect(
        () => build(
          AdjustmentDraft(
            date: today,
            amount: cop(1),
            accountId: 'banco',
            increase: true,
            reason: '',
          ),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('tarjeta: el extracto muestra la deuda en positivo', () {
      final real = ReconciliationRules.balanceFromStatement(visa, cop(630000));
      expect(real, cop(-630000));
      expect(ReconciliationRules.statementFromBalance(visa, real), cop(630000));
      final draft = ReconciliationRules.adjustmentFor(
        account: visa,
        date: today,
        appBalance: cop(-600000),
        realBalance: real,
        reason: 'Intereses del extracto',
      )!;
      // La deuda real es mayor: el ajuste aumenta la deuda.
      expect(build(draft).single.amount, cop(-30000));
    });

    test('no se concilian deudas con personas ni otras monedas', () {
      expect(
        () => ReconciliationRules.adjustmentFor(
          account: accounts['juan']!,
          date: today,
          appBalance: cop(0),
          realBalance: cop(10),
          reason: 'x',
        ),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => ReconciliationRules.adjustmentFor(
          account: banco,
          date: today,
          appBalance: cop(0),
          realBalance: Money.major(10, 'USD'),
          reason: 'x',
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('saldo a una fecha: solo partidas hasta ese día', () {
      final entries = [
        (
          date: LocalDate(2026, 11, 1),
          entry: Entry(accountId: 'banco', amount: cop(100)),
        ),
        (
          date: LocalDate(2026, 11, 26),
          entry: Entry(accountId: 'banco', amount: cop(-30)),
        ),
        (
          date: LocalDate(2026, 11, 27),
          entry: Entry(accountId: 'banco', amount: cop(-5)),
        ),
        (
          date: LocalDate(2026, 11, 2),
          entry: Entry(accountId: 'visa', amount: cop(-7)),
        ),
      ];
      expect(ReconciliationRules.balanceAt(banco, entries, today), cop(70));
      expect(
        ReconciliationRules.balanceAt(banco, entries, LocalDate(2026, 11, 1)),
        cop(100),
      );
    });

    test('el ajuste no es ingreso ni gasto', () {
      final summary = TransactionSummary.of([
        view(TransactionType.adjustment, [('banco', -50000)]),
        view(TransactionType.adjustment, [('banco', 20000)]),
      ]).single;
      expect(summary.income, cop(0));
      expect(summary.expense, cop(0));
    });
  });
}

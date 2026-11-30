import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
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
    account('juan', AccountKind.personReceivable),
    account('ana', AccountKind.personPayable),
    account('usd', AccountKind.bank, currency: 'USD'),
  ])
    a.id: a,
};

const juan = Person(id: 'p-juan', name: 'Juan');
const ana = Person(id: 'p-ana', name: 'Ana');

List<Entry> build(TransactionDraft d, {Money? pending}) =>
    LedgerRules.buildEntries(
      d,
      accounts: accounts,
      categories: const {},
      debtPending: pending,
    );

Debt debt(
  String id,
  Person person,
  int balance, {
  int paid = 0,
  LocalDate? due,
  String currency = 'COP',
}) => Debt(
  account: currency == 'COP'
      ? accounts[id]!
      : account(id, AccountKind.personReceivable, currency: currency),
  person: person,
  balance: Money.major(balance, currency),
  paid: Money.major(paid, currency),
  dueDate: due,
);

void main() {
  group('Préstamos (punto 22)', () {
    test('prestar a Juan: sale del banco, Juan me debe; no es gasto', () {
      final e = build(
        LoanDraft(
          date: today,
          amount: cop(100000),
          accountId: 'banco',
          debtId: 'juan',
        ),
      );
      expect(e.map((x) => (x.accountId, x.amount)), [
        ('banco', cop(-100000)),
        ('juan', cop(100000)),
      ]);
      expect(e.fold(cop(0), (s, x) => s + x.amount), cop(0));
    });

    test('Ana me presta: entra al banco, le debo; no es ingreso', () {
      final e = build(
        LoanDraft(
          date: today,
          amount: cop(300000),
          accountId: 'banco',
          debtId: 'ana',
        ),
      );
      expect(e.map((x) => (x.accountId, x.amount)), [
        ('banco', cop(300000)),
        ('ana', cop(-300000)),
      ]);
    });

    test('pagos parciales en ambos sentidos, nunca más de lo pendiente', () {
      final cobro = build(
        DebtPaymentDraft(
          date: today,
          amount: cop(30000),
          accountId: 'banco',
          debtId: 'juan',
        ),
        pending: cop(100000),
      );
      expect(cobro.map((x) => (x.accountId, x.amount)), [
        ('banco', cop(30000)),
        ('juan', cop(-30000)),
      ]);
      final pago = build(
        DebtPaymentDraft(
          date: today,
          amount: cop(300000),
          accountId: 'banco',
          debtId: 'ana',
        ),
        pending: cop(300000),
      );
      expect(pago.map((x) => (x.accountId, x.amount)), [
        ('banco', cop(-300000)),
        ('ana', cop(300000)),
      ]);
      expect(
        () => build(
          DebtPaymentDraft(
            date: today,
            amount: cop(100001),
            accountId: 'banco',
            debtId: 'juan',
          ),
          pending: cop(100000),
        ),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'message',
            contains(r'$100.000'),
          ),
        ),
      );
      expect(
        () => build(
          DebtPaymentDraft(
            date: today,
            amount: cop(1),
            accountId: 'banco',
            debtId: 'juan',
          ),
          pending: cop(0),
        ),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'message',
            contains('saldada'),
          ),
        ),
      );
    });

    test('solo con dinero disponible, una deuda válida y la misma moneda', () {
      for (final (from, to) in [
        ('visa', 'juan'),
        ('banco', 'visa'),
        ('juan', 'ana'),
        ('usd', 'juan'),
      ]) {
        expect(
          () => build(
            LoanDraft(
              date: today,
              amount: from == 'usd' ? Money.major(1, 'USD') : cop(1),
              accountId: from,
              debtId: to,
            ),
          ),
          throwsA(isA<DomainException>()),
          reason: '$from → $to',
        );
      }
    });

    test('una deuda nunca cambia de sentido', () {
      LedgerRules.checkDebtBalance(
        name: 'x',
        kind: AccountKind.personReceivable,
        balance: cop(0),
      );
      LedgerRules.checkDebtBalance(
        name: 'x',
        kind: AccountKind.personPayable,
        balance: cop(-5),
      );
      expect(
        () => LedgerRules.checkDebtBalance(
          name: 'x',
          kind: AccountKind.personReceivable,
          balance: cop(-1),
        ),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => LedgerRules.checkDebtBalance(
          name: 'x',
          kind: AccountKind.personPayable,
          balance: cop(1),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('se muestran como movimiento entre cuenta y persona', () {
      final tx = TransactionView(
        id: 't',
        type: TransactionType.debtPayment,
        date: today,
        lines: [
          TransactionLine(
            accountId: 'juan',
            accountName: 'Préstamo',
            amount: cop(-30000),
            isPersonDebt: true,
          ),
          TransactionLine(
            accountId: 'banco',
            accountName: 'Banco',
            amount: cop(30000),
          ),
        ],
      );
      expect(tx.amount, cop(30000));
      expect(tx.effect, cop(0));
      expect(tx.mainLine.accountId, 'banco');
      expect(tx.type.isMove, isTrue);
      final draft = tx.toDraft() as DebtPaymentDraft;
      expect((draft.accountId, draft.debtId), ('banco', 'juan'));
    });
  });

  group('Deudas', () {
    test('pendiente, total, saldada y vencida', () {
      final d = debt(
        'juan',
        juan,
        70000,
        paid: 30000,
        due: LocalDate(2026, 11, 25),
      );
      expect(d.direction, DebtDirection.owedToMe);
      expect(d.pending, cop(70000));
      expect(d.total, cop(100000));
      expect(d.isSettled, isFalse);
      expect(d.isOverdue(today), isTrue);
      expect(d.isOverdue(LocalDate(2026, 11, 25)), isFalse);

      final mine = debt('ana', ana, -50000);
      expect(mine.direction, DebtDirection.iOwe);
      expect(mine.pending, cop(50000));

      final paid = debt('juan', juan, 0, paid: 10, due: LocalDate(2026, 1, 1));
      expect(paid.isSettled, isTrue);
      expect(paid.isOverdue(today), isFalse);
      expect(paid.isEmpty, isFalse);
      expect(debt('juan', juan, 0).isEmpty, isTrue);
    });

    test('totales por persona y moneda, sin mezclar monedas', () {
      final byPerson = DebtRules.byPerson([
        debt('juan', juan, 70000),
        debt('juan', juan, 30000),
        debt('ana', juan, -20000),
        debt('juan', juan, 5, currency: 'USD'),
        debt('ana', ana, -50000),
      ]);
      final j = byPerson['p-juan']!;
      final copTotals = j.firstWhere((b) => b.currencyCode == 'COP');
      expect(copTotals.owedToMe, cop(100000));
      expect(copTotals.iOwe, cop(20000));
      expect(copTotals.net, cop(80000));
      expect(
        j.firstWhere((b) => b.currencyCode == 'USD').owedToMe,
        Money.major(5, 'USD'),
      );
      expect(byPerson['p-ana']!.single.iOwe, cop(50000));
    });

    test('validaciones al crear', () {
      DebtInput input({
        int amount = 1000,
        String description = 'Préstamo',
        LocalDate? due,
      }) => DebtInput(
        personId: 'p',
        direction: DebtDirection.owedToMe,
        amount: cop(amount),
        date: today,
        description: description,
        dueDate: due,
      );
      DebtRules.validate(input(due: today));
      expect(
        () => DebtRules.validate(input(amount: 0)),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => DebtRules.validate(input(description: '  ')),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => DebtRules.validate(input(due: LocalDate(2026, 11, 25))),
        throwsA(isA<DomainException>()),
      );
      expect(DebtRules.openingBalance(DebtDirection.iOwe, cop(5)), cop(-5));
    });

    test('en el resumen: me deben = por cobrar, debo = deuda', () {
      final totals = BalanceCalculator.summarize([
        AccountBalance(accounts['banco']!, cop(1000000)),
        AccountBalance(accounts['juan']!, cop(100000)),
        AccountBalance(accounts['ana']!, cop(-300000)),
      ]).single;
      expect(totals.available, cop(1000000));
      expect(totals.receivable, cop(100000));
      expect(totals.debt, cop(300000));
      expect(totals.netWorth, cop(800000));
    });
  });
}

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/debts/debt_history.dart';
import 'package:finanzas_app/domain/debts/debt_overview.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
Money usd(int major) => Money.major(major, 'USD');

Account account(
  String id,
  AccountKind kind, {
  String currency = 'COP',
  int opening = 0,
  bool archived = false,
}) => Account(
  id: id,
  name: id,
  kind: kind,
  currencyCode: currency,
  openingBalance: Money.major(opening, currency),
  openingDate: LocalDate(2026, 12, 1),
  isArchived: archived,
);

const juan = Person(id: 'p-juan', name: 'Juan');

Debt debtOf(Account a, {required int pending, int paid = 0}) {
  final code = a.currencyCode;
  final signed = a.kind == AccountKind.personReceivable ? pending : -pending;
  return Debt(
    account: a,
    person: juan,
    balance: Money.major(signed, code),
    paid: Money.major(paid, code),
  );
}

/// Un movimiento entre una cuenta propia y la deuda [debtId].
TransactionView move(
  String id,
  TransactionType type,
  LocalDate date, {
  required String debtId,
  required Money debt,
  String? accountName = 'Banco A',
  Money? account,
  String? description,
}) => TransactionView(
  id: id,
  type: type,
  date: date,
  description: description,
  lines: [
    if (accountName != null)
      TransactionLine(
        accountId: 'cuenta-$accountName',
        accountName: accountName,
        amount: account ?? -debt,
      ),
    TransactionLine(
      accountId: debtId,
      accountName: 'Deuda',
      amount: debt,
      isPersonDebt: true,
    ),
  ],
);

void main() {
  group('Historial de una deuda (D105)', () {
    final lentAccount = account('prestamo-juan', AccountKind.personReceivable);

    test('nace de un préstamo: dice de qué cuenta salió y sus pagos', () {
      final history = DebtHistoryRules.of(
        debtOf(lentAccount, pending: 30000, paid: 70000),
        [
          // La lista llega del más reciente al más antiguo.
          move(
            'pago2',
            TransactionType.debtPayment,
            LocalDate(2026, 12, 20),
            debtId: lentAccount.id,
            debt: cop(-50000),
            accountName: 'Billetera B',
          ),
          move(
            'pago1',
            TransactionType.debtPayment,
            LocalDate(2026, 12, 10),
            debtId: lentAccount.id,
            debt: cop(-20000),
          ),
          move(
            'presto',
            TransactionType.loan,
            LocalDate(2026, 12, 3),
            debtId: lentAccount.id,
            debt: cop(100000),
          ),
        ],
      );

      expect(history.originKind, DebtOriginKind.moved);
      expect(history.origin!.accountName, 'Banco A');
      expect(history.origin!.date, LocalDate(2026, 12, 3));
      expect(
        history.events.map((e) => (e.kind, e.amount, e.accountName)).toList(),
        [
          (DebtEventKind.lent, cop(100000), 'Banco A'),
          (DebtEventKind.payment, cop(20000), 'Banco A'),
          (DebtEventKind.payment, cop(50000), 'Billetera B'),
        ],
      );
      expect(history.accounts, ['Banco A', 'Billetera B']);
    });

    test('los pagos suman lo pagado y lo demás suma el total', () {
      final d = debtOf(lentAccount, pending: 60000, paid: 70000);
      final history = DebtHistoryRules.of(d, [
        move(
          'a',
          TransactionType.loan,
          LocalDate(2026, 12, 3),
          debtId: lentAccount.id,
          debt: cop(100000),
        ),
        move(
          'b',
          TransactionType.loan,
          LocalDate(2026, 12, 5),
          debtId: lentAccount.id,
          debt: cop(30000),
        ),
        move(
          'c',
          TransactionType.debtPayment,
          LocalDate(2026, 12, 9),
          debtId: lentAccount.id,
          debt: cop(-70000),
        ),
      ]);
      Money sum(bool payments) => history.events
          .where((e) => (e.kind == DebtEventKind.payment) == payments)
          .fold(cop(0), (s, e) => s + e.amount);

      expect(sum(true), d.paid);
      expect(sum(false), d.total);
      expect(history.events[1].kind, DebtEventKind.lentMore);
    });

    test('una deuda que ya existía no movió dinero', () {
      final owed = account(
        'le-debo',
        AccountKind.personPayable,
        opening: -40000,
      );
      final history = DebtHistoryRules.of(
        debtOf(owed, pending: 30000, paid: 10000),
        [
          move(
            'pago',
            TransactionType.debtPayment,
            LocalDate(2026, 12, 4),
            debtId: owed.id,
            debt: cop(10000),
          ),
        ],
      );

      expect(history.originKind, DebtOriginKind.existing);
      expect(history.origin!.accountName, isNull);
      expect(history.origin!.amount, cop(40000));
      expect(history.events.last.kind, DebtEventKind.payment);
    });

    test('la parte de un gasto compartido dice el gasto y quién pagó', () {
      final part = account('parte-juan', AccountKind.personReceivable);
      final tx = TransactionView(
        id: 'cena',
        type: TransactionType.sharedExpense,
        date: LocalDate(2026, 12, 8),
        description: 'Cena',
        lines: [
          TransactionLine(
            accountId: 'banco',
            accountName: 'Banco A',
            amount: cop(-90000),
          ),
          TransactionLine(
            accountId: 'parte-ana',
            accountName: 'Parte de Ana',
            amount: cop(30000),
            isPersonDebt: true,
          ),
          TransactionLine(
            accountId: part.id,
            accountName: 'Parte de Juan',
            amount: cop(30000),
            isPersonDebt: true,
          ),
        ],
      );
      final history = DebtHistoryRules.of(debtOf(part, pending: 30000), [tx]);

      expect(history.originKind, DebtOriginKind.shared);
      expect(history.origin!.concept, 'Cena');
      expect(history.origin!.accountName, 'Banco A');
      expect(history.origin!.amount, cop(30000));
    });

    test('con otra moneda guarda lo que se movió en la cuenta', () {
      final dollars = account(
        'dolares',
        AccountKind.personReceivable,
        currency: 'USD',
      );
      final history = DebtHistoryRules.of(debtOf(dollars, pending: 50), [
        move(
          'x',
          TransactionType.loan,
          LocalDate(2026, 12, 3),
          debtId: dollars.id,
          debt: usd(50),
          account: cop(-200000),
        ),
      ]);

      expect(history.origin!.amount, usd(50));
      expect(history.origin!.accountAmount, cop(200000));
    });

    test('sin movimientos ni saldo inicial, el origen no se sabe', () {
      final history = DebtHistoryRules.of(
        debtOf(lentAccount, pending: 0),
        const [],
      );

      expect(history.originKind, DebtOriginKind.unknown);
      expect(history.events, isEmpty);
    });

    test('ignora los movimientos de otras deudas', () {
      final history = DebtHistoryRules.of(debtOf(lentAccount, pending: 10), [
        move(
          'otra',
          TransactionType.loan,
          LocalDate(2026, 12, 3),
          debtId: 'otra-deuda',
          debt: cop(10),
        ),
      ]);

      expect(history.events, isEmpty);
    });
  });

  group('Desglose de la deuda (D105)', () {
    final balances = [
      AccountBalance(account('banco', AccountKind.bank), cop(500000)),
      AccountBalance(account('visa', AccountKind.creditCard), cop(-120000)),
      AccountBalance(account('master', AccountKind.creditCard), cop(30000)),
      AccountBalance(account('libre', AccountKind.bankLoan), cop(-2000000)),
      AccountBalance(
        account('le-debo', AccountKind.personPayable),
        cop(-40000),
      ),
      AccountBalance(
        account('vieja', AccountKind.personPayable, archived: true),
        cop(-5000),
      ),
      AccountBalance(
        account('me-debe', AccountKind.personReceivable),
        cop(70000),
      ),
      AccountBalance(account('saldada', AccountKind.personReceivable), cop(0)),
      AccountBalance(
        account('usd-visa', AccountKind.creditCard, currency: 'USD'),
        usd(-80),
      ),
    ];

    test('cada total es el mismo de Inicio, también en otra moneda', () {
      final totals = {
        for (final t in BalanceCalculator.summarize(balances))
          t.currencyCode: t,
      };
      for (final o in DebtOverviewRules.of(balances)) {
        expect(o.debtTotal, totals[o.currencyCode]!.debt);
        expect(o.receivableTotal, totals[o.currencyCode]!.receivable);
      }
    });

    test('agrupa por tarjetas, préstamos y personas', () {
      final o = DebtOverviewRules.forCurrency(balances, 'COP');

      expect(
        o.debt
            .map(
              (g) =>
                  (g.source, [for (final i in g.items) i.account.id].join(',')),
            )
            .toList(),
        [
          (DebtSource.cards, 'visa'),
          (DebtSource.loans, 'libre'),
          (DebtSource.people, 'le-debo,vieja'),
        ],
      );
      expect(o.debt.last.total, cop(45000));
      expect(
        o.receivable
            .map(
              (g) =>
                  (g.source, [for (final i in g.items) i.account.id].join(',')),
            )
            .toList(),
        [(DebtSource.cards, 'master'), (DebtSource.people, 'me-debe')],
      );
    });

    test('una moneda sin nada da un desglose vacío', () {
      final o = DebtOverviewRules.forCurrency(balances, 'EUR');

      expect(o.debt, isEmpty);
      expect(o.debtTotal, const Money.zero('EUR'));
    });
  });
}

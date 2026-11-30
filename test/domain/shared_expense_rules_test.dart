import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/ledger/transaction_filter.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');

final today = LocalDate(2026, 11, 26);

Account account(String id, AccountKind kind) => Account(
  id: id,
  name: id,
  kind: kind,
  currencyCode: 'COP',
  openingBalance: cop(0),
  openingDate: today,
);

final accounts = {
  for (final a in [
    account('banco', AccountKind.bank),
    account('juan', AccountKind.personReceivable),
    account('ana', AccountKind.personReceivable),
    account('pedro', AccountKind.personReceivable),
    account('debo-juan', AccountKind.personPayable),
  ])
    a.id: a,
};

const food = Category(
  id: 'food',
  name: 'Restaurantes',
  kind: CategoryKind.expense,
  emoji: '🍽️',
);

SharedPart mine(int share) => SharedPart(share: cop(share));
SharedPart part(String person, int share, {String? debt}) => SharedPart(
  personId: 'p-$person',
  personName: person,
  share: cop(share),
  debtId: debt ?? person,
);

/// Cena de $200.000 entre 4: pagué yo con el banco.
SharedExpenseDraft dinner({List<SharedPart>? parts, int total = 200000}) =>
    SharedExpenseDraft(
      date: today,
      amount: cop(total),
      categoryId: food.id,
      paidByAccountId: 'banco',
      parts:
          parts ??
          [
            mine(50000),
            part('juan', 50000),
            part('ana', 50000),
            part('pedro', 50000),
          ],
    );

List<Entry> build(TransactionDraft d) => LedgerRules.buildEntries(
  d,
  accounts: accounts,
  categories: {food.id: food},
);

void main() {
  group('Reparto en partes iguales', () {
    test(r'$200.000 entre 4 = $50.000 cada uno', () {
      expect(SharedExpenseRules.splitEqually(cop(200000), 4), [
        for (var i = 0; i < 4; i++) cop(50000),
      ]);
    });

    test('lo que no se divide va a quien paga; la suma es exacta', () {
      final shares = SharedExpenseRules.splitEqually(cop(200000), 3);
      expect(shares, [cop(66667), cop(66667), cop(66666)]);
      expect(SharedExpenseRules.splitEqually(cop(100000), 3, first: 2), [
        cop(33333),
        cop(33333),
        cop(33334),
      ]);
      final withCents = SharedExpenseRules.splitEqually(
        const Money(1000050, 'COP'),
        2,
      );
      expect(
        withCents.fold(cop(0), (a, b) => a + b),
        const Money(1000050, 'COP'),
      );
      expect(withCents.first, const Money(500050, 'COP'));
    });
  });

  group('Gasto compartido (punto 23)', () {
    test(r'pagué yo la cena de $200.000 entre 4: mi gasto real es $50.000', () {
      final e = build(dinner());
      expect(e.map((x) => (x.accountId, x.amount)), [
        ('banco', cop(-200000)),
        ('juan', cop(50000)),
        ('ana', cop(50000)),
        ('pedro', cop(50000)),
      ]);
      expect(e.fold(cop(0), (s, x) => s + x.amount), cop(-50000));
    });

    test('pagó Juan: solo queda lo que le debo (mi parte)', () {
      final e = build(
        SharedExpenseDraft(
          date: today,
          amount: cop(200000),
          categoryId: food.id,
          payerPersonId: 'p-juan',
          payerDebtId: 'debo-juan',
          parts: [
            mine(50000),
            part('juan', 50000, debt: 'x'),
            part('ana', 100000, debt: 'x'),
          ],
        ),
      );
      expect(e.single.accountId, 'debo-juan');
      expect(e.single.amount, cop(-50000));
    });

    test('no pagaste: no se registra si no participas', () {
      expect(
        () => build(
          SharedExpenseDraft(
            date: today,
            amount: cop(100),
            categoryId: food.id,
            payerPersonId: 'p-juan',
            payerDebtId: 'debo-juan',
            parts: [mine(0), part('juan', 100)],
          ),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('las partes suman exactamente el total', () {
      expect(
        () => build(
          dinner(parts: [mine(50000), part('juan', 50000), part('ana', 1)]),
        ),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'message',
            contains(r'$100.001'),
          ),
        ),
      );
    });

    test('validaciones: otra persona, sin repetir, partes positivas', () {
      for (final parts in [
        [mine(200000)],
        [mine(100000), part('juan', 50000), part('juan', 50000)],
        [mine(200000), part('juan', 0)],
        [mine(-1), part('juan', 200001)],
      ]) {
        expect(
          () => build(dinner(parts: parts)),
          throwsA(isA<DomainException>()),
          reason: '$parts',
        );
      }
      // Pagar por todos sin participar sí se puede (todo es por cobrar).
      expect(
        build(dinner(parts: [mine(0), part('juan', 200000)])),
        hasLength(2),
      );
    });

    test('quien pagó debe ser una de las personas del gasto', () {
      expect(
        () => build(
          SharedExpenseDraft(
            date: today,
            amount: cop(100),
            categoryId: food.id,
            payerPersonId: 'p-otra',
            payerDebtId: 'debo-juan',
            parts: [mine(50), part('juan', 50)],
          ),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('presupuesto y totales cuentan solo mi parte', () {
      final tx = TransactionView(
        id: 'cena',
        type: TransactionType.sharedExpense,
        date: today,
        categoryId: food.id,
        sharedParts: dinner().parts,
        lines: [
          for (final e in build(dinner()))
            TransactionLine(
              accountId: e.accountId,
              accountName: e.accountId,
              amount: e.amount,
              isPersonDebt: e.accountId != 'banco',
            ),
        ],
      );
      expect(tx.amount, cop(200000), reason: 'el total de la cuenta');
      expect(tx.effect, cop(-50000), reason: 'mi gasto');
      expect(
        BudgetRules.spent(
          [tx],
          categoryId: food.id,
          currencyCode: 'COP',
          month: YearMonth.of(today),
        ),
        cop(50000),
      );
      expect(TransactionSummary.of([tx]).single.expense, cop(50000));
      // Vuelve al mismo borrador para editarlo.
      final draft = tx.toDraft() as SharedExpenseDraft;
      expect(draft.paidByAccountId, 'banco');
      expect(draft.myShare, cop(50000));
      expect(build(draft), hasLength(4));
      // La edición rápida no cambia el total (se reparte entre las partes).
      expect(
        () => draft.withChanges(amount: cop(1)),
        throwsA(isA<DomainException>()),
      );
      expect(
        (draft.withChanges(
          date: LocalDate(2026, 11, 20),
        ) as SharedExpenseDraft).parts,
        hasLength(4),
      );
    });
  });
}

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');

final today = LocalDate(2026, 11, 26);

Account account(
  String id,
  AccountKind kind, {
  int opening = 0,
  String currency = 'COP',
  bool archived = false,
}) => Account(
  id: id,
  name: id,
  kind: kind,
  currencyCode: currency,
  openingBalance: Money.major(opening, currency),
  openingDate: today,
  isArchived: archived,
);

const food = Category(
  id: 'food',
  name: 'Alimentación',
  kind: CategoryKind.expense,
  emoji: '🍽️',
);
const salary = Category(
  id: 'salary',
  name: 'Trabajo',
  kind: CategoryKind.income,
  emoji: '💼',
);
const oldCategory = Category(
  id: 'old',
  name: 'Vieja',
  kind: CategoryKind.expense,
  emoji: '📦',
  isArchived: true,
);

/// Libro de pruebas: aplica borradores y calcula saldos como lo hará la app.
class Ledger {
  Ledger(List<Account> list) : accounts = {for (final a in list) a.id: a};

  final Map<String, Account> accounts;
  final categories = {
    for (final c in [food, salary, oldCategory]) c.id: c,
  };
  final entries = <Entry>[];
  final effects = <Money>[];

  void apply(TransactionDraft d) {
    final e = LedgerRules.buildEntries(
      d,
      accounts: accounts,
      categories: categories,
    );
    entries.addAll(e);
    effects.add(e.map((x) => x.amount).reduce((a, b) => a + b));
  }

  Money balance(String id) =>
      BalanceCalculator.balanceOf(accounts[id]!, entries);

  CurrencyTotals totals() => BalanceCalculator.summarize([
    for (final a in accounts.values) AccountBalance(a, balance(a.id)),
  ]).single;
}

void main() {
  group('Reglas del punto 46', () {
    test('Gasto: \$1.000.000 − \$100.000 = \$900.000', () {
      final l =
          Ledger([account('bancolombia', AccountKind.bank, opening: 1000000)])
            ..apply(
              ExpenseDraft(
                date: today,
                amount: cop(100000),
                accountId: 'bancolombia',
                categoryId: 'food',
              ),
            );
      expect(l.balance('bancolombia'), cop(900000));
      expect(l.totals().available, cop(900000));
      expect(l.effects.single, cop(-100000), reason: 'cuenta como gasto');
    });

    test('Ingreso: \$1.000.000 + \$200.000 = \$1.200.000', () {
      final l =
          Ledger([account('bancolombia', AccountKind.bank, opening: 1000000)])
            ..apply(
              IncomeDraft(
                date: today,
                amount: cop(200000),
                accountId: 'bancolombia',
                categoryId: 'salary',
              ),
            );
      expect(l.balance('bancolombia'), cop(1200000));
      expect(l.totals().available, cop(1200000));
      expect(l.effects.single, cop(200000), reason: 'cuenta como ingreso');
    });

    test('Transferencia: Bancolombia \$1.000.000 → Efectivo \$100.000', () {
      final l =
          Ledger([
            account('bancolombia', AccountKind.bank, opening: 1000000),
            account('efectivo', AccountKind.cash),
          ])..apply(
            TransferDraft(
              date: today,
              amount: cop(100000),
              fromAccountId: 'bancolombia',
              toAccountId: 'efectivo',
            ),
          );
      expect(l.balance('bancolombia'), cop(900000));
      expect(l.balance('efectivo'), cop(100000));
      expect(l.totals().available, cop(1000000), reason: 'total sin cambio');
      expect(l.effects.single, cop(0), reason: 'no es ingreso ni gasto');
    });

    test(
      'Tarjeta: compra \$500.000 → disponible sin cambio, deuda +\$500.000',
      () {
        final l =
            Ledger([
              account('bancolombia', AccountKind.bank, opening: 1000000),
              account('visa', AccountKind.creditCard),
            ])..apply(
              ExpenseDraft(
                date: today,
                amount: cop(500000),
                accountId: 'visa',
                categoryId: 'food',
              ),
            );
        expect(l.totals().available, cop(1000000));
        expect(l.totals().debt, cop(500000));
        expect(
          l.effects.single,
          cop(-500000),
          reason: 'el gasto se registra al comprar',
        );
      },
    );

    test(
      'Ejemplo del punto 4: disponible \$1.000.000 y deuda \$630.000 aparte',
      () {
        final l = Ledger([
          account('efectivo', AccountKind.cash, opening: 300000),
          account('bancolombia', AccountKind.bank, opening: 700000),
          account('visa', AccountKind.creditCard, opening: -630000),
        ]);
        expect(l.totals().available, cop(1000000));
        expect(l.totals().debt, cop(630000));
        expect(l.totals().netWorth, cop(370000));
      },
    );
  });

  group('Validaciones', () {
    late Ledger l;

    setUp(() {
      l = Ledger([
        account('bancolombia', AccountKind.bank, opening: 1000000),
        account('efectivo', AccountKind.cash),
        account('visa', AccountKind.creditCard),
        account('usd', AccountKind.bank, currency: 'USD'),
        account('archivada', AccountKind.bank, archived: true),
        account('juan', AccountKind.personReceivable),
      ]);
    });

    void rejects(TransactionDraft d, Matcher message) => expect(
      () => l.apply(d),
      throwsA(
        isA<DomainException>().having((e) => e.message, 'mensaje', message),
      ),
    );

    test('importe cero o negativo', () {
      rejects(
        ExpenseDraft(
          date: today,
          amount: cop(0),
          accountId: 'efectivo',
          categoryId: 'food',
        ),
        contains('mayor que cero'),
      );
      rejects(
        ExpenseDraft(
          date: today,
          amount: cop(-5),
          accountId: 'efectivo',
          categoryId: 'food',
        ),
        contains('mayor que cero'),
      );
    });

    test('transferencia a la misma cuenta', () {
      rejects(
        TransferDraft(
          date: today,
          amount: cop(1),
          fromAccountId: 'efectivo',
          toAccountId: 'efectivo',
        ),
        contains('distintas'),
      );
    });

    test(
      'una tarjeta no puede recibir ingresos ni ser parte de una transferencia',
      () {
        rejects(
          IncomeDraft(
            date: today,
            amount: cop(1),
            accountId: 'visa',
            categoryId: 'salary',
          ),
          contains('dinero disponible'),
        );
        rejects(
          TransferDraft(
            date: today,
            amount: cop(1),
            fromAccountId: 'bancolombia',
            toAccountId: 'visa',
          ),
          contains('dinero disponible'),
        );
      },
    );

    test('un gasto no se paga con dinero que me deben', () {
      rejects(
        ExpenseDraft(
          date: today,
          amount: cop(1),
          accountId: 'juan',
          categoryId: 'food',
        ),
        contains('No se puede pagar'),
      );
    });

    test('categoría del tipo equivocado', () {
      rejects(
        ExpenseDraft(
          date: today,
          amount: cop(1),
          accountId: 'efectivo',
          categoryId: 'salary',
        ),
        contains('categoría de ingreso'),
      );
      rejects(
        IncomeDraft(
          date: today,
          amount: cop(1),
          accountId: 'efectivo',
          categoryId: 'food',
        ),
        contains('categoría de gasto'),
      );
    });

    test('nunca mezcla monedas en silencio', () {
      rejects(
        ExpenseDraft(
          date: today,
          amount: cop(1),
          accountId: 'usd',
          categoryId: 'food',
        ),
        contains('maneja USD'),
      );
      rejects(
        TransferDraft(
          date: today,
          amount: Money.major(1, 'USD'),
          fromAccountId: 'usd',
          toAccountId: 'efectivo',
        ),
        contains('escribe la tasa de cambio'),
      );
    });

    test('cuenta archivada o categoría desactivada no se usan en movimientos nuevos', () {
      rejects(
        ExpenseDraft(
          date: today,
          amount: cop(1),
          accountId: 'archivada',
          categoryId: 'food',
        ),
        contains('archivada'),
      );
      rejects(
        ExpenseDraft(
          date: today,
          amount: cop(1),
          accountId: 'efectivo',
          categoryId: 'old',
        ),
        contains('desactivada'),
      );
    });

    test('al editar se puede conservar la cuenta archivada que ya usaba', () {
      final original = ExpenseDraft(
        date: today,
        amount: cop(10),
        accountId: 'archivada',
        categoryId: 'old',
      );
      final edited = ExpenseDraft(
        date: today,
        amount: cop(20),
        accountId: 'archivada',
        categoryId: 'old',
      );
      final entries = LedgerRules.buildEntries(
        edited,
        accounts: l.accounts,
        categories: l.categories,
        previous: original,
      );
      expect(entries.single.amount, cop(-20));
    });

    test('cuenta inexistente', () {
      rejects(
        ExpenseDraft(
          date: today,
          amount: cop(1),
          accountId: 'nada',
          categoryId: 'food',
        ),
        contains('cuenta'),
      );
    });
  });

  group('Resumen por moneda', () {
    test('no suma COP con USD', () {
      final totals = BalanceCalculator.summarize([
        AccountBalance(account('a', AccountKind.bank), cop(100)),
        AccountBalance(
          account('b', AccountKind.bank, currency: 'USD'),
          Money.major(5, 'USD'),
        ),
      ]);
      expect(totals, hasLength(2));
      expect(
        totals.firstWhere((t) => t.currencyCode == 'USD').available,
        Money.major(5, 'USD'),
      );
    });

    test('cuentas archivadas siguen contando en el disponible', () {
      final totals = BalanceCalculator.summarize([
        AccountBalance(
          account('a', AccountKind.bank, archived: true),
          cop(100),
        ),
      ]);
      expect(totals.single.available, cop(100));
    });
  });

  group('Saldo insuficiente (D70)', () {
    void check(int before, int after) => LedgerRules.checkFunds(
      name: '"Nequi"',
      before: cop(before),
      after: cop(after),
    );

    test('gastar hasta cero se permite; un peso más, no', () {
      expect(() => check(100, 0), returnsNormally);
      expect(() => check(100, -1), throwsA(isA<DomainException>()));
    });

    test('una cuenta en negativo puede acercarse a cero, no alejarse', () {
      expect(() => check(-100, -50), returnsNormally);
      expect(() => check(-100, -100), returnsNormally);
      expect(() => check(-100, -101), throwsA(isA<DomainException>()));
    });
  });
}

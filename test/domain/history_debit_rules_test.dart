import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/ledger/transaction_filter.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
Money usd(int major) => Money.major(major, 'USD');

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
const fun = Category(
  id: 'fun',
  name: 'Entretenimiento',
  kind: CategoryKind.expense,
  emoji: '🎬',
);
const salary = Category(
  id: 'salary',
  name: 'Trabajo',
  kind: CategoryKind.income,
  emoji: '💼',
);

final bancolombia = account('bancolombia', AccountKind.savings, opening: 1000);
final davivienda = account('davivienda', AccountKind.bank);
final nequi = account('nequi', AccountKind.wallet);
final cash = account('cash', AccountKind.cash);
final visa = account('visa', AccountKind.creditCard);

const debitBancolombia = DebitCard(
  id: 'd1',
  accountId: 'bancolombia',
  name: 'Débito Bancolombia',
  lastDigits: '1234',
);
const oldDebit = DebitCard(
  id: 'd2',
  accountId: 'bancolombia',
  name: 'Débito vieja',
  isArchived: true,
);

final accounts = {
  for (final a in [bancolombia, davivienda, nequi, cash, visa]) a.id: a,
};
const categories = {'food': food, 'fun': fun, 'salary': salary};
const debitCards = {'d1': debitBancolombia, 'd2': oldDebit};

List<Entry> build(TransactionDraft draft, {TransactionDraft? previous}) =>
    LedgerRules.buildEntries(
      draft,
      accounts: accounts,
      categories: categories,
      debitCards: debitCards,
      previous: previous,
    );

ExpenseDraft expense({
  String accountId = 'bancolombia',
  String? card,
  int amount = 50000,
  String categoryId = 'food',
}) => ExpenseDraft(
  date: today,
  amount: cop(amount),
  accountId: accountId,
  categoryId: categoryId,
  debitCardId: card,
);

TransactionView view({
  String id = 't',
  TransactionType type = TransactionType.expense,
  LocalDate? date,
  String? description,
  Category? category = food,
  List<TransactionLine>? lines,
  Money? amount,
  String? debitCardId,
  String? debitCardLabel,
}) {
  final money = amount ?? cop(50000);
  return TransactionView(
    id: id,
    type: type,
    date: date ?? today,
    description: description,
    categoryId: category?.id,
    categoryName: category?.name,
    categoryEmoji: category?.emoji,
    debitCardId: debitCardId,
    debitCardLabel: debitCardLabel,
    lines:
        lines ??
        [
          TransactionLine(
            accountId: 'bancolombia',
            accountName: 'Bancolombia',
            amount: type == TransactionType.income ? money : -money,
          ),
        ],
  );
}

void main() {
  group('Saldos: bancos, billeteras y efectivo por separado', () {
    test('cada tipo de cuenta suma en su grupo y el total es la suma', () {
      final totals = BalanceCalculator.summarize([
        AccountBalance(bancolombia, cop(1000000)),
        AccountBalance(davivienda, cop(500000)),
        AccountBalance(account('corriente', AccountKind.checking), cop(200000)),
        AccountBalance(nequi, cop(80000)),
        AccountBalance(cash, cop(300000)),
        AccountBalance(visa, cop(-630000)),
      ]).single;

      expect(totals.banks, cop(1700000));
      expect(totals.wallets, cop(80000));
      expect(totals.cash, cop(300000));
      expect(totals.available, cop(2080000));
      // La tarjeta es deuda: no resta de ningún grupo del disponible.
      expect(totals.debt, cop(630000));
      expect(totals.of(MoneyBucket.banks), totals.banks);
    });

    test('nunca mezcla monedas', () {
      final totals = BalanceCalculator.summarize([
        AccountBalance(bancolombia, cop(1000)),
        AccountBalance(
          account('usd', AccountKind.bank, currency: 'USD'),
          usd(50),
        ),
      ]);
      expect(totals, hasLength(2));
      expect(totals.firstWhere((t) => t.currencyCode == 'USD').banks, usd(50));
    });

    test('grupo de cada tipo y cuáles admiten tarjeta débito', () {
      expect(AccountKind.savings.bucket, MoneyBucket.banks);
      expect(AccountKind.checking.bucket, MoneyBucket.banks);
      expect(AccountKind.wallet.bucket, MoneyBucket.wallets);
      expect(AccountKind.cash.bucket, MoneyBucket.cash);
      expect(AccountKind.creditCard.bucket, isNull);
      expect(AccountKind.bank.supportsDebitCards, isTrue);
      expect(AccountKind.wallet.supportsDebitCards, isTrue);
      expect(AccountKind.cash.supportsDebitCards, isFalse);
      expect(AccountKind.creditCard.supportsDebitCards, isFalse);
    });
  });

  group('Tarjetas débito', () {
    DebitCardInput input({String name = 'Débito', String? digits}) =>
        DebitCardInput(
          accountId: 'bancolombia',
          name: name,
          lastDigits: digits,
        );

    test('solo nombre y últimos 4 dígitos; nunca el número completo', () {
      expect(
        DebitCardRules.validate(
          input(name: '  Débito  ', digits: ' 1234 '),
          bancolombia,
        ),
        (name: 'Débito', lastDigits: '1234'),
      );
      expect(
        DebitCardRules.validate(input(digits: ''), bancolombia).lastDigits,
        isNull,
      );
      for (final bad in ['4111111111111111', '123', '12a4', '12345']) {
        expect(
          () => DebitCardRules.validate(input(digits: bad), bancolombia),
          throwsA(isA<DomainException>()),
          reason: bad,
        );
      }
      expect(
        () => DebitCardRules.validate(input(name: ' '), bancolombia),
        throwsA(isA<DomainException>()),
      );
    });

    test('solo en cuentas bancarias o billeteras activas', () {
      expect(DebitCardRules.validate(input(), nequi).name, 'Débito');
      for (final bad in [cash, visa, null]) {
        expect(
          () => DebitCardRules.validate(input(), bad),
          throwsA(isA<DomainException>()),
        );
      }
      final archived = account('vieja', AccountKind.bank, archived: true);
      expect(
        () => DebitCardRules.validate(input(), archived),
        throwsA(isA<DomainException>()),
      );
      expect(
        DebitCardRules.validate(
          input(),
          archived,
          keepsArchivedAccount: true,
        ).name,
        'Débito',
      );
    });

    test('etiqueta con los últimos dígitos', () {
      expect(debitBancolombia.label, 'Débito Bancolombia ••1234');
      expect(oldDebit.label, 'Débito vieja');
    });

    test('pagar con débito descuenta de su cuenta: el saldo no cambia de '
        'cálculo', () {
      final withCard = build(expense(card: 'd1'));
      final without = build(expense());
      expect(withCard.single.accountId, 'bancolombia');
      expect(withCard.single.amount, without.single.amount);
    });

    test('la tarjeta debe ser de la cuenta que paga', () {
      expect(
        () => build(expense(accountId: 'davivienda', card: 'd1')),
        throwsA(isA<DomainException>()),
      );
      // Con tarjeta de crédito no hay débito posible.
      expect(
        () => build(expense(accountId: 'visa', card: 'd1')),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => build(expense(card: 'no-existe')),
        throwsA(isA<DomainException>()),
      );
    });

    test('transferencia (p. ej. retiro en cajero) y pago de tarjeta con '
        'débito', () {
      final withdrawal = TransferDraft(
        date: today,
        amount: cop(200000),
        fromAccountId: 'bancolombia',
        toAccountId: 'cash',
        debitCardId: 'd1',
      );
      expect(build(withdrawal), hasLength(2));
      final payment = CardPaymentDraft(
        date: today,
        amount: cop(100000),
        fromAccountId: 'bancolombia',
        cardId: 'visa',
        debitCardId: 'd1',
      );
      expect(build(payment), hasLength(2));
    });

    test('una tarjeta archivada no sirve para pagos nuevos, pero se conserva '
        'al editar uno que ya la usaba', () {
      expect(() => build(expense(card: 'd2')), throwsA(isA<DomainException>()));
      final previous = expense(card: 'd2');
      expect(
        build(expense(card: 'd2', amount: 45000), previous: previous),
        hasLength(1),
      );
    });
  });

  group('"Pagado con / Recibido en"', () {
    test('gasto con débito nombra la tarjeta; sin ella, la cuenta', () {
      expect(
        view(debitCardLabel: 'Débito Bancolombia ••1234').moneyTrail,
        'Pagado con Débito Bancolombia ••1234',
      );
      expect(view().moneyTrail, 'Pagado con Bancolombia');
    });

    test('ingreso: dónde se recibió', () {
      expect(
        view(type: TransactionType.income, category: salary).moneyTrail,
        'Recibido en Bancolombia',
      );
    });

    test('transferencia: origen → destino', () {
      final tx = view(
        type: TransactionType.transfer,
        category: null,
        lines: [
          TransactionLine(
            accountId: 'bancolombia',
            accountName: 'Bancolombia',
            amount: cop(-200000),
          ),
          TransactionLine(
            accountId: 'cash',
            accountName: 'Efectivo',
            amount: cop(200000),
          ),
        ],
      );
      expect(tx.moneyTrail, 'Bancolombia → Efectivo');
    });
  });

  group('Historial: búsqueda', () {
    final lunch = view(id: 'lunch', description: 'Almuerzo restaurante');
    final netflix = view(
      id: 'netflix',
      description: 'Netflix',
      category: fun,
      amount: cop(45000),
      debitCardId: 'd1',
      debitCardLabel: 'Débito Bancolombia ••1234',
    );
    final pay = view(
      id: 'pay',
      type: TransactionType.income,
      category: salary,
      description: 'Pago de Juan',
      amount: cop(2000000),
    );
    final all = [lunch, netflix, pay];

    List<String> search(String q) =>
        TransactionFilter(query: q).apply(all).map((t) => t.id).toList();

    test('sin tildes ni mayúsculas', () {
      expect(search('RESTAURANTE'), ['lunch']);
      expect(search('alimentacion'), ['lunch']);
      expect(search('entretenimiento'), ['netflix']);
    });

    test('por cuenta, tarjeta, persona o importe', () {
      expect(search('bancolombia'), ['lunch', 'netflix', 'pay']);
      expect(search('1234'), ['netflix']);
      expect(search('juan'), ['pay']);
      expect(search('45.000'), ['netflix']);
      expect(search('45000'), ['netflix']);
    });

    test('varias palabras: deben estar todas', () {
      expect(search('netflix bancolombia'), ['netflix']);
      expect(search('netflix juan'), isEmpty);
      expect(search('   '), ['lunch', 'netflix', 'pay']);
    });
  });

  group('Historial: filtros', () {
    final nov1 = view(id: 'nov1', date: LocalDate(2026, 11, 1));
    final nov15 = view(
      id: 'nov15',
      date: LocalDate(2026, 11, 15),
      category: fun,
      amount: cop(120000),
    );
    final transfer = view(
      id: 'transfer',
      type: TransactionType.transfer,
      category: null,
      lines: [
        TransactionLine(
          accountId: 'bancolombia',
          accountName: 'Bancolombia',
          amount: cop(-200000),
        ),
        TransactionLine(
          accountId: 'cash',
          accountName: 'Efectivo',
          amount: cop(200000),
        ),
      ],
    );
    final dollars = view(
      id: 'usd',
      amount: usd(30),
      lines: [
        TransactionLine(accountId: 'usd', accountName: 'USD', amount: usd(-30)),
      ],
    );
    final all = [nov1, nov15, transfer, dollars];

    List<String> ids(TransactionFilter f) =>
        f.apply(all).map((t) => t.id).toList();

    test('fecha: ambos extremos incluidos', () {
      expect(
        ids(
          TransactionFilter(
            from: LocalDate(2026, 11, 1),
            to: LocalDate(2026, 11, 15),
          ),
        ),
        ['nov1', 'nov15'],
      );
    });

    test('tipo, categoría, cuenta (como origen o destino) y moneda', () {
      expect(ids(const TransactionFilter(types: {TransactionType.transfer})), [
        'transfer',
      ]);
      expect(ids(const TransactionFilter(categoryIds: {'fun'})), ['nov15']);
      expect(ids(const TransactionFilter(accountIds: {'cash'})), ['transfer']);
      expect(ids(const TransactionFilter(currencyCode: 'USD')), ['usd']);
    });

    test('importe: rango incluido y solo en la misma moneda', () {
      final f = TransactionFilter(
        minAmount: cop(50000),
        maxAmount: cop(120000),
      );
      expect(ids(f), ['nov1', 'nov15']);
      expect(ids(TransactionFilter(minAmount: cop(150000))), ['transfer']);
    });

    test('se combinan y se cuentan; limpiar conserva la búsqueda', () {
      final f = TransactionFilter(
        query: 'entretenimiento',
        categoryIds: const {'fun', 'food'},
        from: LocalDate(2026, 11, 10),
      );
      expect(ids(f), ['nov15']);
      expect(f.activeFilterCount, 2);
      expect(f.clearFilters().activeFilterCount, 0);
      expect(f.clearFilters().query, 'entretenimiento');
      expect(const TransactionFilter().isEmpty, isTrue);
    });

    test('totales del resultado: transferencias no son ingreso ni gasto', () {
      final income = view(
        id: 'in',
        type: TransactionType.income,
        category: salary,
        amount: cop(1000000),
      );
      final summary = TransactionSummary.of([nov1, nov15, transfer, income]);
      final copSummary = summary.single;
      expect(copSummary.expense, cop(170000));
      expect(copSummary.income, cop(1000000));
      expect(copSummary.net, cop(830000));
      expect(TransactionSummary.of(all), hasLength(2));
    });
  });

  group('Edición rápida', () {
    test('cambia importe, fecha o categoría y conserva lo demás', () {
      final original = ExpenseDraft(
        date: today,
        amount: cop(50000),
        accountId: 'bancolombia',
        categoryId: 'food',
        description: 'Almuerzo',
        debitCardId: 'd1',
      );
      final changed = original.withChanges(
        amount: cop(45000),
        categoryId: 'fun',
        date: LocalDate(2026, 11, 25),
      ) as ExpenseDraft;
      expect(changed.amount, cop(45000));
      expect(changed.categoryId, 'fun');
      expect(changed.date, LocalDate(2026, 11, 25));
      expect(changed.accountId, 'bancolombia');
      expect(changed.debitCardId, 'd1');
      expect(changed.description, 'Almuerzo');
      // Y sigue siendo válido para las reglas.
      expect(build(changed).single.amount, cop(-45000));
    });

    test('a cuotas: conserva el número de cuotas', () {
      final purchase = ExpenseDraft(
        date: today,
        amount: cop(300000),
        accountId: 'visa',
        categoryId: 'food',
        installments: 3,
      );
      expect(
        (purchase.withChanges(
          amount: cop(270000),
        ) as ExpenseDraft).installments,
        3,
      );
    });

    test('una transferencia no tiene categoría: se ignora', () {
      final t = TransferDraft(
        date: today,
        amount: cop(1000),
        fromAccountId: 'bancolombia',
        toAccountId: 'cash',
      );
      final changed = t.withChanges(categoryId: 'food') as TransferDraft;
      expect(LedgerRules.categoryOf(changed), isNull);
    });
  });
}

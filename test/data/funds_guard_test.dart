import 'package:drift/drift.dart' show Variable;
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debit_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_import_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_loan_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 12, 10);

Matcher get noFunds => throwsA(
  isA<DomainException>().having(
    (e) => e.message,
    'mensaje',
    contains('Saldo insuficiente'),
  ),
);

/// D70: ninguna cuenta de dinero disponible queda en negativo.
void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftCardRepository cards;
  late String nequi;
  late String bank;
  late String food;
  late String salary;

  Future<String> account(String name, int opening) => accounts.create(
    AccountInput(
      name: name,
      kind: AccountKind.wallet,
      currencyCode: 'COP',
      openingBalance: cop(opening),
      openingDate: today,
    ),
  );

  Future<Money> balance(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  Future<int> transactions() async =>
      (await ledger.watchTransactions().first).length;

  ExpenseDraft expense(int amount, {String? from, String? card}) =>
      ExpenseDraft(
        date: today,
        amount: cop(amount),
        accountId: from ?? nequi,
        categoryId: food,
        debitCardId: card,
      );

  IncomeDraft income(int amount) => IncomeDraft(
    date: today,
    amount: cop(amount),
    accountId: nequi,
    categoryId: salary,
  );

  /// Deja [nequi] en negativo, como pudo quedar antes de D70.
  Future<void> overdraw(int major) => db.customUpdate(
    'UPDATE accounts SET opening_balance = ? WHERE id = ?',
    variables: [
      Variable.withInt(cop(-major).minor),
      Variable.withString(nequi),
    ],
    updates: {db.accountTable},
  );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    cards = DriftCardRepository(db, ledger);
    nequi = await account('Nequi', 20000);
    bank = await account('Banco', 500000);
    final cats = await DriftCategoryRepository(db).watchAll().first;
    food = cats.firstWhere((c) => c.name == 'Alimentación').id;
    salary = cats.firstWhere((c) => c.name == 'Trabajo').id;
  });

  tearDown(() => db.close());

  test('un gasto mayor al saldo no se registra y dice qué falta', () async {
    await expectLater(
      ledger.record(expense(50000)),
      throwsA(
        isA<DomainException>().having(
          (e) => e.message,
          'mensaje',
          allOf(
            contains('Saldo insuficiente en "Nequi"'),
            contains(r'$20.000'),
            contains(r'-$30.000'),
          ),
        ),
      ),
    );
    expect(await balance(nequi), cop(20000));
    expect(await transactions(), 0);
  });

  test('se puede gastar hasta dejarla exactamente en cero', () async {
    await ledger.record(expense(20000));
    expect(await balance(nequi), cop(0));
    await expectLater(ledger.record(expense(1)), noFunds);
  });

  test('con tarjeta débito, el mensaje la nombra', () async {
    final card = await DriftDebitCardRepository(db).create(
      DebitCardInput(accountId: nequi, name: 'Nequi Visa', lastDigits: '5625'),
    );
    await expectLater(
      ledger.record(expense(50000, card: card)),
      throwsA(
        isA<DomainException>().having(
          (e) => e.message,
          'mensaje',
          contains('Saldo insuficiente en la tarjeta "Nequi Visa ••5625"'),
        ),
      ),
    );
  });

  test('transferir más de lo que hay se rechaza y no mueve nada', () async {
    await expectLater(
      ledger.record(
        TransferDraft(
          date: today,
          amount: cop(30000),
          fromAccountId: nequi,
          toAccountId: bank,
        ),
      ),
      noFunds,
    );
    expect(await balance(nequi), cop(20000));
    expect(await balance(bank), cop(500000));
  });

  test('la tarjeta de crédito sí puede deber, pero no se paga sin '
      'saldo', () async {
    final visa = await cards.create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(1000000),
        currentDebt: cop(0),
        openingDate: today,
        statementDay: 15,
        dueDay: 30,
      ),
    );
    await ledger.record(expense(300000, from: visa));
    expect(await balance(visa), cop(-300000));
    await expectLater(
      cards.recordPayment(
        CardPaymentDraft(
          date: today,
          amount: cop(300000),
          fromAccountId: nequi,
          cardId: visa,
        ),
      ),
      noFunds,
    );
    expect(await balance(visa), cop(-300000));
  });

  group('editar y eliminar', () {
    test('subir un gasto por encima del saldo se rechaza', () async {
      final id = await ledger.record(expense(15000));
      await expectLater(ledger.update(id, expense(25000)), noFunds);
      expect(await balance(nequi), cop(5000));
      await ledger.update(id, expense(20000));
      expect(await balance(nequi), cop(0));
    });

    test('eliminar o bajar un ingreso ya gastado se rechaza', () async {
      final id = await ledger.record(income(80000));
      await ledger.record(expense(90000));
      await expectLater(ledger.delete(id), noFunds);
      await expectLater(ledger.update(id, income(10000)), noFunds);
      expect(await balance(nequi), cop(10000));
      expect(await transactions(), 2);
    });

    test('deshacer la eliminación de un gasto también se revisa', () async {
      final id = await ledger.record(expense(15000));
      await ledger.delete(id);
      await ledger.record(expense(10000));
      await expectLater(ledger.undoDelete(id), noFunds);
      expect(await balance(nequi), cop(10000));
    });
  });

  group('una cuenta que ya estaba en negativo', () {
    setUp(() => overdraw(50000));

    test('recibe dinero aunque no alcance a llegar a cero', () async {
      await ledger.record(income(30000));
      expect(await balance(nequi), cop(-20000));
    });

    test('no admite más gastos', () async {
      await expectLater(ledger.record(expense(1000)), noFunds);
    });

    test('no bloquea los movimientos de las demás cuentas', () async {
      await ledger.record(expense(10000, from: bank));
      expect(await balance(bank), cop(490000));
    });

    test('admite bajar o eliminar un gasto', () async {
      await db.customUpdate(
        'UPDATE accounts SET opening_balance = 0 WHERE id = ?',
        variables: [Variable.withString(nequi)],
      );
      await ledger.record(income(40000));
      final id = await ledger.record(expense(40000));
      await overdraw(50000);
      await ledger.update(id, expense(30000));
      expect(await balance(nequi), cop(-40000));
      await ledger.delete(id);
      expect(await balance(nequi), cop(-10000));
    });
  });

  group('saldo inicial', () {
    AccountInput input(int opening) => AccountInput(
      name: 'Nequi',
      kind: AccountKind.wallet,
      currencyCode: 'COP',
      openingBalance: cop(opening),
      openingDate: today,
    );

    test('no puede nacer en negativo', () async {
      await expectLater(account('Otra', -1), throwsA(isA<DomainException>()));
    });

    test('no puede bajar de lo ya gastado', () async {
      await ledger.record(expense(15000));
      await expectLater(accounts.update(nequi, input(10000)), noFunds);
      expect(await balance(nequi), cop(5000));
      await accounts.update(nequi, input(15000));
      expect(await balance(nequi), cop(0));
    });
  });

  group('importar', () {
    test('cuenta el saldo final, sin importar el orden del archivo', () async {
      await DriftImportRepository(
        db,
        ledger,
      ).importDrafts('a.csv', [expense(90000), income(100000)]);
      expect(await balance(nequi), cop(30000));
    });

    test('si al final no alcanza, no entra nada', () async {
      await expectLater(
        DriftImportRepository(
          db,
          ledger,
        ).importDrafts('a.csv', [income(10000), expense(90000)]),
        noFunds,
      );
      expect(await balance(nequi), cop(20000));
      expect(await transactions(), 0);
    });

    test('no se deshace si ya se gastó lo importado', () async {
      final imports = DriftImportRepository(db, ledger);
      final id = await imports.importDrafts('a.csv', [income(100000)]);
      await ledger.record(expense(110000));
      await expectLater(imports.undo(id), noFunds);
      expect(await balance(nequi), cop(10000));
    });
  });

  test('un préstamo cuyo dinero ya se gastó no se elimina', () async {
    final loans = DriftLoanRepository(db, ledger);
    final id = await loans.create(
      LoanInput(
        name: 'Préstamo',
        terms: LoanTerms(
          principal: cop(1200000),
          termCount: 12,
          installment: cop(100000),
          insurance: cop(0),
          firstDue: LocalDate(2027, 1, 10),
        ),
        pending: cop(1200000),
        startDate: today,
        depositAccountId: nequi,
      ),
    );
    await ledger.record(expense(1100000));
    await expectLater(loans.delete(id), noFunds);
    expect(await balance(nequi), cop(120000));
  });

  group('recurrentes automáticos', () {
    late DriftRecurringRepository recurring;

    Future<String> rule(String name, int amount, String from) =>
        recurring.create(
          RecurringInput(
            type: TransactionType.expense,
            amount: cop(amount),
            accountId: from,
            categoryId: food,
            description: name,
            frequency: RecurrenceFrequency.monthly,
            startDate: LocalDate(2026, 10, 5),
            isAutomatic: true,
          ),
        );

    Future<LocalDate> next(String id) async =>
        (await recurring.watchRules().first)
            .firstWhere((r) => r.id == id)
            .nextDate;

    setUp(() => recurring = DriftRecurringRepository(db, ledger));

    test('sin saldo queda pendiente y no frena a los demás', () async {
      final poor = await rule('Gimnasio', 90000, nequi);
      final rich = await rule('Arriendo', 100000, bank);
      expect(await recurring.generateAutomatic(today), 3);
      expect(await balance(nequi), cop(20000));
      expect(await balance(bank), cop(200000));
      expect(await next(poor), LocalDate(2026, 10, 5));
      expect(await next(rich), LocalDate(2027, 1, 5));

      // Al llegar el dinero, se registra solo.
      await ledger.record(income(300000));
      expect(await recurring.generateAutomatic(today), 3);
      expect(await balance(nequi), cop(50000));
    });

    test('si alcanza para algunas fechas, registra esas', () async {
      final id = await rule('Streaming', 8000, nequi);
      expect(await recurring.generateAutomatic(today), 2);
      expect(await balance(nequi), cop(4000));
      expect(await next(id), LocalDate(2026, 12, 5));
    });
  });
}

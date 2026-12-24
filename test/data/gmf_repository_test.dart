import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 12, 22);

/// El cuatro por mil (D106) en la base de datos real.
void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late String banco;
  late String ahorros;
  late String dolares;
  late String food;
  late String salary;

  Future<Money> balance(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  Future<TransactionView> only() async =>
      (await ledger.watchTransactions().first).single;

  Future<String> account(String name, int major, [String currency = 'COP']) =>
      accounts.create(
        AccountInput(
          name: name,
          kind: AccountKind.bank,
          currencyCode: currency,
          openingBalance: Money.major(major, currency),
          openingDate: today,
        ),
      );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    banco = await account('Banco', 500000);
    ahorros = await account('Ahorros', 0);
    dolares = await account('Dólares', 1000, 'USD');
    final cats = await DriftCategoryRepository(db).watchAll().first;
    food = cats.firstWhere((c) => c.name == 'Alimentación').id;
    salary = cats.firstWhere((c) => c.name == 'Trabajo').id;
  });

  tearDown(() => db.close());

  ExpenseDraft expense(int amount, {int? gmf}) => ExpenseDraft(
    date: today,
    amount: cop(amount),
    gmf: gmf == null ? null : cop(gmf),
    accountId: banco,
    categoryId: food,
  );

  test(
    'un gasto con 4×1.000 descuenta el total y guarda el impuesto aparte',
    () async {
      await ledger.record(expense(100000, gmf: 400));
      expect(await balance(banco), cop(399600));
      final tx = await only();
      expect(tx.amount, cop(100000));
      expect(tx.gmf, cop(400));
      expect(tx.total, cop(100400));
      expect(tx.toDraft().gmf, cop(400));
    },
  );

  test('sin activarlo, el movimiento queda como siempre', () async {
    await ledger.record(expense(100000));
    expect(await balance(banco), cop(400000));
    expect((await only()).gmf, isNull);
  });

  test('editar varias veces no duplica el impuesto', () async {
    final id = await ledger.record(expense(100000, gmf: 400));
    for (var i = 0; i < 3; i++) {
      await ledger.update(id, (await only()).toDraft());
    }
    expect(await balance(banco), cop(399600));
    await ledger.update(id, expense(200000, gmf: 800));
    expect(await balance(banco), cop(299200));
    // Apagarlo devuelve el impuesto a la cuenta.
    await ledger.update(id, expense(200000));
    expect(await balance(banco), cop(300000));
    expect((await only()).gmf, isNull);
  });

  test('ingreso neto y transferencia con costo', () async {
    await ledger.record(
      IncomeDraft(
        date: today,
        amount: cop(100000),
        gmf: cop(400),
        accountId: ahorros,
        categoryId: salary,
      ),
    );
    expect(await balance(ahorros), cop(99600));
    await ledger.record(
      TransferDraft(
        date: today,
        amount: cop(100000),
        gmf: cop(400),
        fromAccountId: banco,
        toAccountId: ahorros,
      ),
    );
    expect(await balance(banco), cop(399600));
    expect(await balance(ahorros), cop(199600));
  });

  test('no se guarda en otra moneda', () async {
    await expectLater(
      ledger.record(
        ExpenseDraft(
          date: today,
          amount: Money.major(10, 'USD'),
          gmf: Money.major(1, 'USD'),
          accountId: dolares,
          categoryId: food,
        ),
      ),
      throwsA(isA<DomainException>()),
    );
    expect(await ledger.watchTransactions().first, isEmpty);
  });

  test('sin saldo para el impuesto, no se registra', () async {
    await expectLater(
      ledger.record(expense(500000, gmf: 2000)),
      throwsA(isA<DomainException>()),
    );
    expect(await balance(banco), cop(500000));
  });

  test('eliminar y deshacer lo conserva', () async {
    final id = await ledger.record(expense(100000, gmf: 400));
    await ledger.delete(id);
    expect(await balance(banco), cop(500000));
    await ledger.undoDelete(id);
    expect(await balance(banco), cop(399600));
    expect((await only()).gmf, cop(400));
  });
}

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debt_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftDebtRepository debts;
  late String bank;
  late String food;
  late Map<String, String> people;

  Future<TransactionView> tx(String id) async =>
      (await ledger.watchTransactions().first).firstWhere((t) => t.id == id);

  Future<List<Debt>> visibleDebts() async => [
    for (final d in await debts.watchDebts().first)
      if (!d.isEmpty) d,
  ];

  Future<CurrencyTotals> totals() async =>
      BalanceCalculator.summarize(await accounts.watchBalances().first).single;

  SharedPart part(String name, int share) =>
      SharedPart(personId: people[name], share: cop(share));

  SharedExpenseDraft dinner({int total = 200000, List<SharedPart>? parts}) =>
      SharedExpenseDraft(
        date: today,
        amount: cop(total),
        categoryId: food,
        description: 'Cena cumpleaños',
        paidByAccountId: bank,
        parts:
            parts ??
            [
              SharedPart(share: cop(50000)),
              part('Juan', 50000),
              part('Ana', 50000),
              part('Pedro', 50000),
            ],
      );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    debts = DriftDebtRepository(db, ledger);
    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: today,
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    food = cats.firstWhere((c) => c.name == 'Alimentación').id;
    people = {
      for (final name in ['Juan', 'Ana', 'Pedro'])
        name: await debts.createPerson(PersonInput(name: name)),
    };
  });

  tearDown(() => db.close());

  test(r'pagué la cena: −$200.000 del banco, $150.000 por cobrar', () async {
    final id = await ledger.record(dinner());
    final t = await tx(id);
    expect(t.type, TransactionType.sharedExpense);
    expect(t.amount, cop(200000));
    expect(t.effect, cop(-50000));
    expect(t.sharedParts!.map((p) => (p.personName, p.share)), [
      (null, cop(50000)),
      ('Juan', cop(50000)),
      ('Ana', cop(50000)),
      ('Pedro', cop(50000)),
    ]);
    expect(t.sharedParts!.first.isPayer, isTrue);
    final all = await totals();
    expect(all.available, cop(800000));
    expect(all.receivable, cop(150000));
    // Cada parte es una deuda con su estado.
    final list = await visibleDebts();
    final byName = [
      for (final d in list) (d.person.name, d.pending, d.description),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    expect(byName, [
      for (final n in ['Ana', 'Juan', 'Pedro'])
        (n, cop(50000), 'Cena cumpleaños'),
    ]);
  });

  test('Juan paga su parte: queda saldada; el gasto ya no se puede '
      'eliminar sin quitar ese pago', () async {
    final id = await ledger.record(dinner());
    final juanDebt = (await tx(id)).sharedParts![1].debtId!;
    await ledger.record(
      DebtPaymentDraft(
        date: today,
        amount: cop(50000),
        accountId: bank,
        debtId: juanDebt,
      ),
    );
    final juan = (await visibleDebts()).firstWhere((d) => d.id == juanDebt);
    expect(juan.isSettled, isTrue);
    await expectLater(ledger.delete(id), throwsA(isA<DomainException>()));
    expect((await totals()).receivable, cop(100000));
  });

  test('pagó Juan: le debo mi parte', () async {
    final id = await ledger.record(
      SharedExpenseDraft(
        date: today,
        amount: cop(120000),
        categoryId: food,
        payerPersonId: people['Juan'],
        parts: [
          SharedPart(share: cop(40000)),
          part('Juan', 40000),
          part('Ana', 40000),
        ],
      ),
    );
    final t = await tx(id);
    expect(t.effect, cop(-40000));
    expect(t.moneyTrail, 'Pagó Juan');
    expect(t.sharedParts![1].isPayer, isTrue);
    final owed = (await visibleDebts()).single;
    expect(owed.direction, DebtDirection.iOwe);
    expect(owed.pending, cop(40000));
    expect((await totals()).available, cop(1000000));
    expect((await totals()).debt, cop(40000));
  });

  test('editar total y partes conserva las mismas deudas', () async {
    final id = await ledger.record(dinner());
    final before = (await tx(id)).sharedParts!.map((p) => p.debtId).toList();
    final draft = (await tx(id)).toDraft() as SharedExpenseDraft;
    await ledger.update(
      id,
      draft.copyWith(
        amount: cop(240000),
        description: 'Cena',
        parts: [for (final p in draft.parts) p.copyWith(share: cop(60000))],
      ),
    );
    final after = await tx(id);
    expect(after.sharedParts!.map((p) => p.debtId), before);
    expect(after.effect, cop(-60000));
    final list = await visibleDebts();
    expect(list, hasLength(3));
    expect(list.every((d) => d.pending == cop(60000)), isTrue);
    expect(list.every((d) => d.description == 'Cena'), isTrue);
    // Quitar a Pedro: su deuda queda vacía y deja de mostrarse.
    await ledger.update(
      id,
      draft.copyWith(
        parts: [
          SharedPart(share: cop(100000)),
          draft.parts[1],
          draft.parts[2],
        ],
      ),
    );
    expect(await visibleDebts(), hasLength(2));
  });

  test('eliminar el gasto (sin pagos) deja las deudas en cero', () async {
    final id = await ledger.record(dinner());
    await ledger.delete(id);
    expect(await visibleDebts(), isEmpty);
    expect((await totals()).available, cop(1000000));
    await ledger.undoDelete(id);
    expect(await visibleDebts(), hasLength(3));
  });

  test('un gasto compartido no cambia de tipo', () async {
    final id = await ledger.record(dinner());
    await expectLater(
      ledger.update(
        id,
        ExpenseDraft(
          date: today,
          amount: cop(1),
          accountId: bank,
          categoryId: food,
        ),
      ),
      throwsA(isA<DomainException>()),
    );
  });
}

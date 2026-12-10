import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);
final today = d(2026, 11, 26);

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftCardRepository cards;

  late String bank;
  late String visa;
  late String shopping;

  Future<CurrencyTotals> totals() async =>
      BalanceCalculator.summarize(await accounts.watchBalances().first).single;

  Future<CardSummary> card(String id) async =>
      (await cards.watchCards().first).firstWhere((c) => c.account.id == id);

  Future<InstallmentPlanView> onlyPlan(String cardId) async =>
      (await cards.watchPlans(cardId).first).single;

  Future<List<(String, String)>> allPlans() async => [
    for (final p in await cards.watchPlans().first) (p.cardName, p.title),
  ];

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');

  Future<String> buy(int amount, {int installments = 1, LocalDate? date}) =>
      ledger.record(
        ExpenseDraft(
          date: date ?? today,
          amount: cop(amount),
          accountId: visa,
          categoryId: shopping,
          description: 'Televisor',
          installments: installments,
        ),
      );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    cards = DriftCardRepository(db, ledger);

    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: today,
      ),
    );
    // Corte el 30, pago el 15 del mes siguiente.
    visa = await cards.create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(3000000),
        currentDebt: cop(0),
        openingDate: today,
        statementDay: 30,
        dueDay: 15,
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    shopping = cats.firstWhere((c) => c.name == 'Compras').id;
  });

  tearDown(() => db.close());

  group('Crear tarjeta', () {
    test('la deuda inicial es deuda, no dinero disponible', () async {
      final id = await cards.create(
        CardInput(
          name: 'Mastercard',
          institution: 'Davivienda',
          currencyCode: 'COP',
          creditLimit: cop(2000000),
          currentDebt: cop(450000),
          openingDate: today,
          statementDay: 15,
          dueDay: 30,
        ),
      );
      final c = await card(id);
      expect(c.account.kind, AccountKind.creditCard);
      expect(c.debt, cop(450000));
      expect(c.availableCredit, cop(1550000));
      final t = await totals();
      expect(t.available, cop(1000000));
      expect(t.debt, cop(450000));
    });

    test('nombre repetido o datos inválidos no crean nada', () async {
      final before = await count('accounts');
      CardInput input(String name, int dueDay) => CardInput(
        name: name,
        currencyCode: 'COP',
        creditLimit: cop(1),
        currentDebt: cop(0),
        openingDate: today,
        statementDay: 30,
        dueDay: dueDay,
      );
      await expectLater(
        cards.create(input('visa', 15)),
        throwsA(isA<DomainException>()),
      );
      await expectLater(
        cards.create(input('Otra', 30)),
        throwsA(isA<DomainException>()),
      );
      expect(await count('accounts'), before);
      expect(await count('card_details'), 1);
    });
  });

  group('Compras a cuotas', () {
    test(r'$1.200.000 a 12 cuotas: deuda por el total y calendario desde el '
        'próximo pago', () async {
      await buy(1200000, installments: 12);

      final c = await card(visa);
      expect(c.debt, cop(1200000));
      expect(c.pendingPrincipal, cop(1200000));
      expect((await totals()).available, cop(1000000));

      final plan = await onlyPlan(visa);
      expect(plan.count, 12);
      expect(plan.total, cop(1200000));
      expect(plan.title, 'Televisor');
      expect(plan.installments.first.dueDate, d(2026, 12, 15));
      expect(plan.installments.last.dueDate, d(2027, 11, 15));
      expect(plan.installments.every((i) => !i.isPaid), isTrue);

      // Solo la primera cuota vence en el próximo pago.
      expect(c.suggestedPayment(today), cop(100000));

      final tx = (await ledger.watchTransactions().first).single;
      expect(tx.installmentCount, 12);
      expect(tx.toDraft(), isA<ExpenseDraft>());
      expect((tx.toDraft() as ExpenseDraft).installments, 12);
    });

    test('una compra a 1 cuota no crea calendario', () async {
      await buy(80000);
      expect(await count('installment_plans'), 0);
      expect((await card(visa)).suggestedPayment(today), cop(80000));
    });

    test('editar importe o cuotas regenera el calendario', () async {
      final id = await buy(1200000, installments: 12);
      await ledger.update(
        id,
        ExpenseDraft(
          date: today,
          amount: cop(900000),
          accountId: visa,
          categoryId: shopping,
          installments: 3,
        ),
      );
      final plan = await onlyPlan(visa);
      expect(plan.count, 3);
      expect(plan.total, cop(900000));
      expect(await count('installments'), 3);
      expect((await card(visa)).debt, cop(900000));
    });

    test('pasar a 1 cuota o a otra cuenta elimina el calendario', () async {
      final id = await buy(600000, installments: 6);
      await ledger.update(
        id,
        ExpenseDraft(
          date: today,
          amount: cop(600000),
          accountId: bank,
          categoryId: shopping,
        ),
      );
      expect(await count('installment_plans'), 0);
      expect(await count('installments'), 0);
      expect((await card(visa)).debt, cop(0));
    });

    test('con cuotas pagadas no se cambia el importe (y nada cambia), pero '
        'sí la descripción', () async {
      final id = await buy(1200000, installments: 12);
      final first = (await onlyPlan(visa)).installments.first;
      await cards.setInstallmentPaidManually(first.id, paidOn: today);

      await expectLater(
        ledger.update(
          id,
          ExpenseDraft(
            date: today,
            amount: cop(1000000),
            accountId: visa,
            categoryId: shopping,
            installments: 12,
          ),
        ),
        throwsA(isA<DomainException>()),
      );
      expect((await card(visa)).debt, cop(1200000));
      expect((await onlyPlan(visa)).paidCount, 1);

      await ledger.update(
        id,
        ExpenseDraft(
          date: today,
          amount: cop(1200000),
          accountId: visa,
          categoryId: shopping,
          description: 'TV sala',
          installments: 12,
        ),
      );
      final plan = await onlyPlan(visa);
      expect(plan.title, 'TV sala');
      expect(plan.paidCount, 1);
    });

    test('eliminar la compra la saca de la deuda y del calendario; deshacer '
        'la devuelve', () async {
      final id = await buy(1200000, installments: 12);
      await ledger.delete(id);
      expect((await card(visa)).debt, cop(0));
      expect((await card(visa)).pendingPrincipal, cop(0));
      expect(await cards.watchPlans(visa).first, isEmpty);

      await ledger.undoDelete(id);
      expect((await card(visa)).debt, cop(1200000));
      expect((await onlyPlan(visa)).count, 12);
    });

    test('cuotas solo en tarjetas con días configurados', () async {
      await expectLater(
        ledger.record(
          ExpenseDraft(
            date: today,
            amount: cop(100000),
            accountId: bank,
            categoryId: shopping,
            installments: 3,
          ),
        ),
        throwsA(isA<DomainException>()),
      );
      expect(await count('transactions'), 0);
    });
  });

  test(
    'las compras a cuotas de todas las tarjetas, sin las eliminadas',
    () async {
      final master = await cards.create(
        CardInput(
          name: 'Master',
          currencyCode: 'COP',
          creditLimit: cop(3000000),
          currentDebt: cop(0),
          openingDate: today,
          statementDay: 30,
          dueDay: 15,
        ),
      );
      final id = await buy(900000, installments: 3);
      await ledger.record(
        ExpenseDraft(
          date: d(2026, 11, 20),
          amount: cop(400000),
          accountId: master,
          categoryId: shopping,
          description: 'Celular',
          installments: 4,
        ),
      );
      expect(await allPlans(), [('Visa', 'Televisor'), ('Master', 'Celular')]);
      await ledger.delete(id);
      expect(await allPlans(), [('Master', 'Celular')]);
    },
  );

  test('esencial o flexible: se conserva al editar la compra', () async {
    final id = await buy(900000, installments: 3);
    expect((await onlyPlan(visa)).priority, RecurringPriority.essential);
    await cards.updatePlanPriority(
      (await onlyPlan(visa)).id,
      RecurringPriority.flexible,
    );
    expect((await onlyPlan(visa)).priority, RecurringPriority.flexible);

    // Cambiar el importe rehace el calendario, no la elección.
    final tx = (await ledger.watchTransactions().first).single;
    await ledger.update(id, tx.toDraft().withChanges(amount: cop(600000)));
    final plan = await onlyPlan(visa);
    expect(
      (plan.total, plan.priority),
      (cop(600000), RecurringPriority.flexible),
    );

    await ledger.delete(id);
    await ledger.undoDelete(id);
    expect((await onlyPlan(visa)).priority, RecurringPriority.flexible);
    await expectLater(
      cards.updatePlanPriority('no existe', RecurringPriority.flexible),
      throwsA(isA<DomainException>()),
    );
  });

  group('Pago de tarjeta', () {
    test('reduce la cuenta y la deuda, no es gasto, y marca cuotas', () async {
      await buy(1200000, installments: 12);
      await buy(50000);
      final firstInstallment = (await onlyPlan(visa)).installments.first;

      await cards.recordPayment(
        CardPaymentDraft(
          date: today,
          amount: cop(150000),
          fromAccountId: bank,
          cardId: visa,
        ),
        installmentIds: {firstInstallment.id},
      );

      final t = await totals();
      expect(t.available, cop(850000));
      expect(t.debt, cop(1100000));

      final txs = await ledger.watchTransactions().first;
      final payment = txs.firstWhere(
        (t) => t.type == TransactionType.cardPayment,
      );
      expect(payment.effect, cop(0), reason: 'un pago no es un gasto');
      expect(payment.amount, cop(150000));
      final spent = txs
          .map((t) => t.effect)
          .where((m) => m.isNegative)
          .fold(cop(0), (s, m) => s + m);
      expect(spent, cop(-1250000), reason: 'el gasto se cuenta una sola vez');

      final plan = await onlyPlan(visa);
      expect(plan.paidCount, 1);
      expect(plan.pendingPrincipal, cop(1100000));
      expect(plan.nextPending!.number, 2);
    });

    test('eliminar el pago devuelve las cuotas a pendientes; deshacer las '
        'vuelve a marcar', () async {
      await buy(300000, installments: 3);
      final first = (await onlyPlan(visa)).installments.first;
      final paymentId = await cards.recordPayment(
        CardPaymentDraft(
          date: today,
          amount: cop(100000),
          fromAccountId: bank,
          cardId: visa,
        ),
        installmentIds: {first.id},
      );
      expect((await onlyPlan(visa)).paidCount, 1);

      await ledger.delete(paymentId);
      expect((await onlyPlan(visa)).paidCount, 0);
      expect((await card(visa)).debt, cop(300000));
      expect((await totals()).available, cop(1000000));

      await ledger.undoDelete(paymentId);
      expect((await onlyPlan(visa)).paidCount, 1);
    });

    test(
      'una cuota de otra tarjeta o ya pagada: no se registra nada',
      () async {
        final other = await cards.create(
          CardInput(
            name: 'Amex',
            currencyCode: 'COP',
            creditLimit: cop(1000000),
            currentDebt: cop(0),
            openingDate: today,
            statementDay: 10,
            dueDay: 25,
          ),
        );
        await ledger.record(
          ExpenseDraft(
            date: today,
            amount: cop(200000),
            accountId: other,
            categoryId: shopping,
            installments: 2,
          ),
        );
        final foreign = (await onlyPlan(other)).installments.first;

        await expectLater(
          cards.recordPayment(
            CardPaymentDraft(
              date: today,
              amount: cop(100000),
              fromAccountId: bank,
              cardId: visa,
            ),
            installmentIds: {foreign.id},
          ),
          throwsA(isA<DomainException>()),
        );
        expect(await count('transactions'), 1, reason: 'todo o nada');
        expect((await totals()).available, cop(1000000));

        await cards.setInstallmentPaidManually(foreign.id, paidOn: today);
        await expectLater(
          cards.recordPayment(
            CardPaymentDraft(
              date: today,
              amount: cop(100000),
              fromAccountId: bank,
              cardId: other,
            ),
            installmentIds: {foreign.id},
          ),
          throwsA(isA<DomainException>()),
        );
        expect(await count('transactions'), 1);
      },
    );

    test('si el pago se cambia a otra tarjeta, sus cuotas quedan '
        'pendientes', () async {
      await buy(300000, installments: 3);
      final first = (await onlyPlan(visa)).installments.first;
      final paymentId = await cards.recordPayment(
        CardPaymentDraft(
          date: today,
          amount: cop(100000),
          fromAccountId: bank,
          cardId: visa,
        ),
        installmentIds: {first.id},
      );
      final other = await cards.create(
        CardInput(
          name: 'Amex',
          currencyCode: 'COP',
          creditLimit: cop(1000000),
          currentDebt: cop(500000),
          openingDate: today,
          statementDay: 10,
          dueDay: 25,
        ),
      );
      await ledger.update(
        paymentId,
        CardPaymentDraft(
          date: today,
          amount: cop(100000),
          fromAccountId: bank,
          cardId: other,
        ),
      );
      expect((await onlyPlan(visa)).paidCount, 0);
      expect((await card(other)).debt, cop(400000));
    });

    test('marcar y desmarcar una cuota a mano', () async {
      await buy(300000, installments: 3);
      final first = (await onlyPlan(visa)).installments.first;
      await cards.setInstallmentPaidManually(first.id, paidOn: today);
      final paid = (await onlyPlan(visa)).installments.first;
      expect(paid.isPaid, isTrue);
      expect(paid.paidManuallyOn, today);

      await cards.setInstallmentPaidManually(first.id, paidOn: null);
      expect((await onlyPlan(visa)).paidCount, 0);
      // Marcar a mano no mueve dinero.
      expect((await card(visa)).debt, cop(300000));
    });
  });

  group('Cuota de manejo', () {
    Future<void> setFee(LocalDate next, {FeeFrequency? frequency}) =>
        cards.update(
          visa,
          CardInput(
            name: 'Visa',
            currencyCode: 'COP',
            creditLimit: cop(3000000),
            currentDebt: cop(0),
            openingDate: d(2026, 1, 1),
            statementDay: 30,
            dueDay: 15,
            fee: HandlingFee(
              amount: cop(30000),
              frequency: frequency ?? FeeFrequency.monthly,
              nextChargeDate: next,
            ),
          ),
        );

    test(
      'genera los cobros vencidos como cargo de tarjeta (gasto + deuda)',
      () async {
        await setFee(d(2026, 9, 30));
        expect(await cards.generateDueFees(today), 2);

        final fees = (await ledger.watchTransactions().first)
            .where((t) => t.type == TransactionType.cardFee)
            .toList();
        expect(fees.map((t) => t.date), [d(2026, 10, 30), d(2026, 9, 30)]);
        expect(fees.every((t) => t.categoryName == 'Cuota de manejo'), isTrue);
        expect(fees.first.effect, cop(-30000));
        expect((await card(visa)).debt, cop(60000));
        expect((await totals()).available, cop(1000000));
        expect((await card(visa)).details.fee!.nextChargeDate, d(2026, 11, 30));
      },
    );

    test(
      'es idempotente: repetir (o llamar dos veces a la vez) no duplica',
      () async {
        await setFee(d(2026, 10, 30));
        final results = await Future.wait([
          cards.generateDueFees(today),
          cards.generateDueFees(today),
        ]);
        expect(results.reduce((a, b) => a + b), 1);
        expect(await cards.generateDueFees(today), 0);
        expect((await card(visa)).debt, cop(30000));
      },
    );

    test('no cobra en tarjetas archivadas', () async {
      await setFee(d(2026, 10, 30));
      await accounts.setArchived(visa, archived: true);
      expect(await cards.generateDueFees(today), 0);
    });

    test(
      'si la categoría fue desactivada, la reactiva para poder cobrar',
      () async {
        final categories = DriftCategoryRepository(db);
        final feeCategory = (await categories.watchAll().first).firstWhere(
          (c) => c.name == DefaultCategories.cardFee,
        );
        await categories.setArchived(feeCategory.id, archived: true);
        await setFee(d(2026, 11, 26));
        expect(await cards.generateDueFees(today), 1);
        final again = (await categories.watchAll().first).firstWhere(
          (c) => c.id == feeCategory.id,
        );
        expect(again.isArchived, isFalse);
      },
    );
  });

  group('Planes anteriores a la app (D24)', () {
    late String master;

    setUp(() async {
      master = await cards.create(
        CardInput(
          name: 'Master',
          currencyCode: 'COP',
          creditLimit: cop(5000000),
          currentDebt: cop(1500000),
          openingDate: today,
          statementDay: 30,
          dueDay: 15,
        ),
      );
    });

    LegacyPlanInput nevera({int pending = 800000}) => LegacyPlanInput(
      cardId: master,
      description: 'Nevera',
      totalCount: 12,
      paidCount: 4,
      pending: cop(pending),
      nextDue: d(2026, 12, 15),
    );

    test('solo agrega el calendario: la deuda no cambia', () async {
      final before = await card(master);
      final planId = await cards.createLegacyPlan(nevera());
      final after = await card(master);
      expect(after.debt, before.debt);
      expect(after.debt, cop(1500000));
      expect(after.pendingPrincipal, cop(800000));
      // El pago sugerido deja por fuera las cuotas que vencen después.
      expect(after.suggestedPayment(today), cop(800000));

      final plan = await onlyPlan(master);
      expect(plan.id, planId);
      expect(plan.isLegacy, isTrue);
      expect(plan.title, 'Nevera');
      expect((plan.paidCount, plan.count), (4, 12));
      expect(plan.installments.first.number, 5);
      expect(await count('transactions'), 0);
    });

    test('un pago de tarjeta puede cubrir sus cuotas', () async {
      await cards.createLegacyPlan(nevera());
      final first = (await onlyPlan(master)).installments.first;
      await cards.recordPayment(
        CardPaymentDraft(
          date: today,
          amount: cop(100000),
          fromAccountId: bank,
          cardId: master,
        ),
        installmentIds: {first.id},
      );
      final plan = await onlyPlan(master);
      expect(plan.paidCount, 5);
      expect((await card(master)).debt, cop(1400000));
    });

    test(
      'todos los planes anteriores juntos no superan la deuda inicial',
      () async {
        await cards.createLegacyPlan(nevera());
        await expectLater(
          cards.createLegacyPlan(nevera()),
          throwsA(isA<DomainException>()),
        );
        await cards.createLegacyPlan(nevera(pending: 700000));
        expect(await cards.watchPlans(master).first, hasLength(2));
      },
    );

    test('se quita sin tocar saldos; una compra a cuotas no', () async {
      final legacy = await cards.createLegacyPlan(nevera());
      await cards.deleteLegacyPlan(legacy);
      expect(await cards.watchPlans(master).first, isEmpty);
      expect(await count('installments'), 0);

      final purchase = await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(300000),
          accountId: master,
          categoryId: shopping,
          installments: 3,
        ),
      );
      final plan = await onlyPlan(master);
      expect(plan.transactionId, purchase);
      await expectLater(
        cards.deleteLegacyPlan(plan.id),
        throwsA(isA<DomainException>()),
      );
    });
  });
}

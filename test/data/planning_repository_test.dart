import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/notifications/drift_notification_log.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_budget_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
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

final throwsDomain = throwsA(isA<DomainException>());

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftCategoryRepository categories;
  late DriftLedgerRepository ledger;
  late DriftBudgetRepository budgets;
  late DriftRecurringRepository recurring;

  late String bank;
  late String cash;
  late String housing;
  late String food;
  late String salary;

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');

  Future<RecurringRule> ruleOf(String id) async =>
      (await recurring.watchRules().first).firstWhere((r) => r.id == id);

  Future<Money> available() async =>
      BalanceCalculator.summarize(await accounts.watchBalances().first)
          .single
          .available;

  RecurringInput rent({
    LocalDate? start,
    bool automatic = false,
    String? account,
    LocalDate? end,
    RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
  }) => RecurringInput(
    type: TransactionType.expense,
    amount: cop(1500000),
    accountId: account ?? bank,
    categoryId: housing,
    description: 'Arriendo',
    frequency: frequency,
    startDate: start ?? d(2026, 11, 5),
    endDate: end,
    isAutomatic: automatic,
  );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    categories = DriftCategoryRepository(db);
    ledger = DriftLedgerRepository(db);
    budgets = DriftBudgetRepository(db);
    recurring = DriftRecurringRepository(db, ledger);

    cash = (await accounts.watchBalances().first).single.account.id;
    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(5000000),
        openingDate: d(2026, 1, 1),
      ),
    );
    final cats = await categories.watchAll().first;
    housing = cats.firstWhere((c) => c.name == 'Vivienda').id;
    food = cats.firstWhere((c) => c.name == 'Alimentación').id;
    salary = cats.firstWhere((c) => c.name == 'Trabajo').id;
  });

  tearDown(() => db.close());

  group('Presupuestos', () {
    test('crear, editar y eliminar', () async {
      final id = await budgets.create(
        BudgetInput(categoryId: food, limit: cop(800000)),
      );
      var all = await budgets.watchAll().first;
      expect(all.single.limit, cop(800000));
      expect(all.single.alertPercent, 80);

      await budgets.update(
        id,
        BudgetInput(categoryId: food, limit: cop(900000), alertPercent: 90),
      );
      all = await budgets.watchAll().first;
      expect(all.single.limit, cop(900000));
      expect(all.single.alertPercent, 90);

      await budgets.delete(id);
      expect(await budgets.watchAll().first, isEmpty);
    });

    test('uno por categoría y moneda; solo categorías de gasto', () async {
      await budgets.create(BudgetInput(categoryId: food, limit: cop(1)));
      await expectLater(
        budgets.create(BudgetInput(categoryId: food, limit: cop(2))),
        throwsDomain,
      );
      await expectLater(
        budgets.create(BudgetInput(categoryId: salary, limit: cop(2))),
        throwsDomain,
      );
      expect(await count('budgets'), 1);
    });

    test('borrar una categoría sin movimientos borra su presupuesto', () async {
      final id = await categories.create(
        const CategoryInput(
          name: 'Mascotas',
          kind: CategoryKind.expense,
          emoji: '🐶',
        ),
      );
      await budgets.create(BudgetInput(categoryId: id, limit: cop(100000)));
      await categories.deleteIfUnused(id);
      expect(await count('budgets'), 0);
    });
  });

  group('Recurrentes', () {
    test(
      'confirmar registra el movimiento real, lo vincula y avanza',
      () async {
        final id = await recurring.create(rent());
        final txId = await recurring.confirm(
          id,
          d(2026, 11, 5),
          amount: cop(1450000),
          date: d(2026, 11, 6),
        );

        final tx = (await ledger.watchTransactions().first).single;
        expect(tx.id, txId);
        expect(tx.amount, cop(1450000));
        expect(tx.date, d(2026, 11, 6));
        expect(tx.description, 'Arriendo');
        expect(await available(), cop(3550000));

        final linked = await db
            .customSelect('SELECT recurring_rule_id FROM transactions')
            .getSingle();
        expect(linked.read<String>('recurring_rule_id'), id);
        expect((await ruleOf(id)).nextDate, d(2026, 12, 5));
      },
    );

    test('confirmar dos veces la misma ocurrencia no duplica', () async {
      final id = await recurring.create(rent());
      await recurring.confirm(id, d(2026, 11, 5));
      await expectLater(recurring.confirm(id, d(2026, 11, 5)), throwsDomain);
      // También si los dos toques llegan a la vez.
      final id2 = await recurring.create(rent(start: d(2026, 11, 10)));
      final results = await Future.wait([
        recurring
            .confirm(id2, d(2026, 11, 10))
            .then((_) => 1, onError: (_) => 0),
        recurring
            .confirm(id2, d(2026, 11, 10))
            .then((_) => 1, onError: (_) => 0),
      ]);
      expect(results.reduce((a, b) => a + b), 1);
      expect(await count('transactions'), 2);
    });

    test('omitir avanza sin registrar dinero', () async {
      final id = await recurring.create(rent());
      await recurring.skip(id, d(2026, 11, 5));
      expect(await count('transactions'), 0);
      expect((await ruleOf(id)).nextDate, d(2026, 12, 5));
      expect(await available(), cop(5000000));
    });

    test('una regla inválida no se crea (cuenta archivada, transferencia a '
        'la misma cuenta)', () async {
      await accounts.setArchived(cash, archived: true);
      await expectLater(recurring.create(rent(account: cash)), throwsDomain);
      await expectLater(
        recurring.create(
          RecurringInput(
            type: TransactionType.transfer,
            amount: cop(100000),
            accountId: bank,
            toAccountId: bank,
            frequency: RecurrenceFrequency.monthly,
            startDate: today,
          ),
        ),
        throwsDomain,
      );
      expect(await count('recurring_rules'), 0);
    });

    test('automáticos: registra todo lo vencido una sola vez', () async {
      final id = await recurring.create(
        RecurringInput(
          type: TransactionType.income,
          amount: cop(3000000),
          accountId: bank,
          categoryId: salary,
          description: 'Salario',
          frequency: RecurrenceFrequency.monthly,
          startDate: d(2026, 9, 30),
          isAutomatic: true,
        ),
      );
      final results = await Future.wait([
        recurring.generateAutomatic(today),
        recurring.generateAutomatic(today),
      ]);
      expect(results.reduce((a, b) => a + b), 2); // 30 sep y 30 oct
      expect(await recurring.generateAutomatic(today), 0);
      expect(await count('transactions'), 2);
      expect((await ruleOf(id)).nextDate, d(2026, 11, 30));
      final dates = (await ledger.watchTransactions().first).map((t) => t.date);
      expect(dates, [d(2026, 10, 30), d(2026, 9, 30)]);
    });

    test('un automático inválido no bloquea a los demás', () async {
      await recurring.create(rent(account: cash, automatic: true));
      await recurring.create(rent(start: d(2026, 11, 20), automatic: true));
      await accounts.setArchived(cash, archived: true);
      expect(await recurring.generateAutomatic(today), 1);
    });

    test('respeta la fecha final', () async {
      final id = await recurring.create(
        rent(start: d(2026, 9, 5), end: d(2026, 10, 31), automatic: true),
      );
      expect(await recurring.generateAutomatic(today), 2);
      final rule = await ruleOf(id);
      expect(rule.isFinished, isTrue);
      await expectLater(recurring.confirm(id, rule.nextDate), throwsDomain);
    });

    test(
      'al reactivar una regla pausada no quedan pendientes del pasado',
      () async {
        final id = await recurring.create(rent(start: d(2026, 6, 5)));
        await recurring.setPaused(id, paused: true);
        expect((await ruleOf(id)).isPaused, isTrue);
        expect(
          RecurrenceRules.pending(await recurring.watchRules().first, today),
          isEmpty,
        );
        await expectLater(recurring.confirm(id, d(2026, 6, 5)), throwsDomain);

        await recurring.setPaused(id, paused: false, today: today);
        final rule = await ruleOf(id);
        expect(rule.isPaused, isFalse);
        expect(rule.nextDate, d(2026, 12, 5));
      },
    );

    test('esencial o flexible: se guarda, se cambia y no se pierde al pausar '
        '(D61)', () async {
      final id = await recurring.create(rent());
      expect((await ruleOf(id)).priority, RecurringPriority.essential);

      final gym = await recurring.create(
        RecurringInput(
          type: TransactionType.expense,
          amount: cop(80000),
          accountId: bank,
          categoryId: housing,
          description: 'Gimnasio',
          frequency: RecurrenceFrequency.monthly,
          startDate: d(2026, 11, 10),
          priority: RecurringPriority.flexible,
        ),
      );
      expect((await ruleOf(gym)).priority, RecurringPriority.flexible);

      await recurring.update(
        id,
        RecurringInput(
          type: TransactionType.expense,
          amount: cop(1500000),
          accountId: bank,
          categoryId: housing,
          description: 'Arriendo',
          frequency: RecurrenceFrequency.monthly,
          startDate: d(2026, 11, 5),
          priority: RecurringPriority.flexible,
        ),
        today: today,
      );
      expect((await ruleOf(id)).priority, RecurringPriority.flexible);

      await recurring.setPaused(gym, paused: true);
      await recurring.setPaused(gym, paused: false, today: today);
      expect((await ruleOf(gym)).priority, RecurringPriority.flexible);
    });

    test('cambiar la frecuencia no crea pendientes anteriores', () async {
      final id = await recurring.create(rent(start: d(2026, 10, 5)));
      await recurring.confirm(id, d(2026, 10, 5));
      await recurring.update(
        id,
        rent(start: d(2026, 10, 5), frequency: RecurrenceFrequency.weekly),
        today: today,
      );
      // Semanal desde el 5 oct: 5, 12, 19, 26 oct, 2 nov… La próxima no es
      // anterior al 5 nov que estaba pendiente.
      expect((await ruleOf(id)).nextDate, d(2026, 11, 9));
    });

    test('una fecha lejana no se queda al cambiar el inicio (D85)', () async {
      final id = await recurring.create(rent(start: d(2027, 5, 1)));
      await recurring.update(id, rent(start: d(2026, 11, 1)), today: today);
      expect((await ruleOf(id)).nextDate, d(2026, 12, 1));
    });

    test('activar el registro automático no registra fechas pasadas; desde '
        'ahí, cada una en su fecha (D85)', () async {
      final id = await recurring.create(rent(start: d(2026, 11, 1)));
      await recurring.update(
        id,
        rent(start: d(2026, 11, 1), automatic: true),
        today: today,
      );
      final created = await recurring.create(
        rent(start: d(2026, 10, 15), automatic: true),
        today: today,
      );
      expect(await recurring.generateAutomatic(today), 0);
      expect((await ruleOf(id)).nextDate, d(2026, 12, 1));
      expect((await ruleOf(created)).nextDate, d(2026, 12, 15));

      // Aunque se abra días después, queda con la fecha que tocaba.
      expect(await recurring.generateAutomatic(d(2026, 12, 4)), 1);
      final tx = (await ledger.watchTransactions().first).single;
      expect(tx.date, d(2026, 12, 1));
      expect((await ruleOf(id)).nextDate, d(2027, 1, 1));
    });

    test(
      'las reglas que ya quedaron lejos se corrigen una vez (D85)',
      () async {
        final far = await recurring.create(rent(start: d(2026, 11, 1)));
        final paid = await recurring.create(rent(start: d(2026, 11, 5)));
        await recurring.confirm(paid, d(2026, 11, 5));
        await db.customStatement(
          "UPDATE recurring_rules SET next_date = '2027-05-01' WHERE id = ?",
          [far],
        );
        expect(await recurring.repairDates(today), 1);
        expect((await ruleOf(far)).nextDate, d(2026, 12, 1));
        expect((await ruleOf(paid)).nextDate, d(2026, 12, 5));
        expect(await recurring.repairDates(today), 0);
      },
    );

    test('borrar la regla conserva sus movimientos', () async {
      final id = await recurring.create(rent());
      await recurring.confirm(id, d(2026, 11, 5));
      await recurring.delete(id);
      expect(await count('transactions'), 1);
      expect(await available(), cop(3500000));
    });

    test('una cuenta o categoría usada en una regla no se borra', () async {
      final unused = await accounts.create(
        AccountInput(
          name: 'Nequi',
          kind: AccountKind.wallet,
          currencyCode: 'COP',
          openingBalance: cop(0),
          openingDate: today,
        ),
      );
      final pets = await categories.create(
        const CategoryInput(
          name: 'Mascotas',
          kind: CategoryKind.expense,
          emoji: '🐶',
        ),
      );
      await recurring.create(
        RecurringInput(
          type: TransactionType.expense,
          amount: cop(80000),
          accountId: unused,
          categoryId: pets,
          frequency: RecurrenceFrequency.monthly,
          startDate: d(2026, 12, 1),
        ),
      );
      await expectLater(accounts.deleteIfUnused(unused), throwsDomain);
      await expectLater(categories.deleteIfUnused(pets), throwsDomain);
    });
  });

  group('Registro de avisos', () {
    test('un aviso se marca como enviado una sola vez', () async {
      final log = DriftNotificationLog(db);
      expect(await log.markSent('budget:x:2026-11:warning'), isTrue);
      expect(await log.markSent('budget:x:2026-11:warning'), isFalse);
      expect(await log.sentKeys(), {'budget:x:2026-11:warning'});
    });
  });
}

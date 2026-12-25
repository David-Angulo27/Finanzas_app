import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debt_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/achievements.dart';
import '../helpers/emoji_finder.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

void main() {
  late AppDatabase db;
  late String bancolombia;

  setUp(() async {
    db = createTestDatabase();
    bancolombia = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    await DriftLedgerRepository(db).record(
      ExpenseDraft(
        date: today.addDays(-3),
        amount: cop(200000),
        accountId: bancolombia,
        categoryId: cats.firstWhere((c) => c.name == 'Compras').id,
        description: 'Zapatos',
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 11, 26, 10)),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
  }

  /// Lee de la base de datos fuera del reloj simulado de la prueba.
  Future<T> read<T>(WidgetTester tester, Future<T> Function() query) async =>
      (await tester.runAsync(query)) as T;

  Future<Money> balance(WidgetTester tester, String id) => read(
    tester,
    () async => (await DriftAccountRepository(
      db,
    ).watchBalances().first).firstWhere((b) => b.account.id == id).balance,
  );

  testWidgets('devolución desde el historial: queda ligada al gasto', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Movimientos').last);
    await tester.pumpAndSettle();

    await tester.longPress(find.text('Zapatos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar devolución'));
    await tester.pumpAndSettle();

    // Propone devolver el total; se cambia a una devolución parcial.
    expect(find.text('Puedes devolver hasta \$200.000'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('refund-amount')), '50000');
    await tester.tap(find.widgetWithText(FilledButton, 'Registrar devolución'));
    await tester.pumpAndSettle();

    expect(find.textContaining(r'Devuelto $50.000'), findsOneWidget);
    expect(await balance(tester, bancolombia), cop(850000));
    final refund = await read(
      tester,
      () async => (await DriftLedgerRepository(db).watchTransactions().first)
          .firstWhere((t) => t.type == TransactionType.refund),
    );
    expect(refund.categoryName, 'Compras');
    expect(refund.mainLine.accountId, bancolombia);
  });

  testWidgets(r'conciliar: app $800.000, banco $750.000 → ajuste con motivo', (
    tester,
  ) async {
    await pumpHome(tester);
    await showOnHome(tester, find.text('Administrar'));
    await tester.tap(find.text('Administrar'));
    await tester.pumpAndSettle();
    // La cuenta abre su pantalla (D90); conciliar está en su barra.
    await tester.tap(find.text('Bancolombia'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account-reconcile')));
    await settleBackgroundTasks(tester);

    expect(
      tester.widget<Text>(find.byKey(const Key('app-balance'))).data,
      r'$800.000',
    );
    await tester.enterText(find.byKey(const Key('real-balance')), '750000');
    await tester.pumpAndSettle();
    expect(find.textContaining(r'Diferencia: -$50.000'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('adjustment-reason')),
      'Cuota de manejo de la cuenta',
    );
    await tester.tap(find.text(r'Registrar ajuste de -$50.000'));
    await tester.pumpAndSettle();

    expect(await balance(tester, bancolombia), cop(750000));
    final adjustment = await read(
      tester,
      () async => (await DriftLedgerRepository(db).watchTransactions().first)
          .firstWhere((t) => t.type == TransactionType.adjustment),
    );
    expect(adjustment.description, 'Cuota de manejo de la cuenta');
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.reconciled), 1);
  });

  testWidgets('deuda: le presto a Juan y me paga una parte', (tester) async {
    await pumpHome(tester);
    await showOnHome(tester, find.byKey(const Key('home-people')));
    await tester.tap(find.byKey(const Key('home-people')));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Nueva deuda'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-person')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('person-name')), 'Juan');
    await tester.tap(find.text('Guardar'));
    await settleBackgroundTasks(tester);

    await tester.enterText(find.byKey(const Key('debt-amount')), '100000');
    await tester.tap(find.text('Registrar deuda'));
    await settleBackgroundTasks(tester);

    expect(find.text(r'Te debe $100.000'), findsOneWidget);
    // Prestar no es gastar: el dinero pasó a "te deben".
    expect(await balance(tester, bancolombia), cop(700000));

    await tester.tap(find.text('Juan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Me pagó'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('debt-movement-amount')),
      '30000',
    );
    await tester.tap(find.text('Registrar'));
    await settleBackgroundTasks(tester);

    expect(find.textContaining(r'Te debe $70.000'), findsOneWidget);
    final debt = await read(
      tester,
      () async => (await DriftDebtRepository(
        db,
        DriftLedgerRepository(db),
      ).watchDebts().first).single,
    );
    expect(debt.pending, cop(70000));
    expect(debt.paid, cop(30000));
    expect(debt.direction, DebtDirection.owedToMe);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.withFriends), 1);
  });

  testWidgets('una deuda atrasada dice "venció"; una a tiempo, "vence"', (
    tester,
  ) async {
    final debts = DriftDebtRepository(db, DriftLedgerRepository(db));
    final juan = await debts.createPerson(const PersonInput(name: 'Juan'));
    for (final due in [today.addDays(-1), today]) {
      await debts.createDebt(
        DebtInput(
          personId: juan,
          direction: DebtDirection.owedToMe,
          amount: cop(50000),
          date: today.addDays(-5),
          description: 'Préstamo',
          dueDate: due,
          accountId: bancolombia,
        ),
      );
    }
    await pumpHome(tester);
    await showOnHome(tester, find.byKey(const Key('home-people')));
    await tester.tap(find.byKey(const Key('home-people')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Juan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('· venció '), findsOneWidget);
    expect(find.textContaining('· vence '), findsOneWidget);
  });

  testWidgets(r'gasto compartido: cena de $200.000 entre 3, pagué yo', (
    tester,
  ) async {
    await read(tester, () async {
      final debts = DriftDebtRepository(db, DriftLedgerRepository(db));
      await debts.createPerson(const PersonInput(name: 'Juan'));
      await debts.createPerson(const PersonInput(name: 'Ana'));
    });
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '200000');
    await tester.enterText(find.byKey(const Key('description')), 'Cena');
    await tester.tap(findEmojiText('🍽️ Alimentación'));
    await tester.tap(find.byKey(const Key('split-button')));
    await settleBackgroundTasks(tester);

    // Lo escrito pasa al panel de gasto compartido.
    expect(find.text('Gasto compartido'), findsOneWidget);
    for (final name in ['Juan', 'Ana']) {
      await tester.ensureVisible(find.widgetWithText(FilterChip, name));
      await tester.tap(find.widgetWithText(FilterChip, name));
      await tester.pumpAndSettle();
    }
    // El peso que sobra lo pone quien pagó.
    expect(
      tester.widget<Text>(find.byKey(const Key('shared-summary'))).data,
      r'Tu gasto: $66.667 · Te deben: $133.333',
    );
    await tester.tap(find.text('Guardar'));
    await settleBackgroundTasks(tester);

    expect(await balance(tester, bancolombia), cop(600000));
    final cena = await read(
      tester,
      () async => (await DriftLedgerRepository(db).watchTransactions().first)
          .firstWhere((t) => t.type == TransactionType.sharedExpense),
    );
    expect(cena.description, 'Cena');
    expect(cena.effect, cop(-66667));
    expect(cena.categoryName, 'Alimentación');
    final pending = await read(
      tester,
      () async => [
        for (final d in await DriftDebtRepository(
          db,
          DriftLedgerRepository(db),
        ).watchDebts().first)
          if (!d.isEmpty) d.pending,
      ],
    );
    // El orden entre dos personas creadas en el mismo instante no está definido.
    expect(pending, unorderedEquals([cop(66667), cop(66666)]));
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.withFriends), 1);
  });
}

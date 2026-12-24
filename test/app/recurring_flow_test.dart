import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debit_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');

/// Recurrentes (D61): reactivar una regla pausada, esenciales y flexibles,
/// totales y cuotas de manejo de las tarjetas.
void main() {
  late AppDatabase db;
  late FakeNotificationScheduler notifications;

  setUp(() async {
    db = createTestDatabase();
    notifications = FakeNotificationScheduler();
    final ledger = DriftLedgerRepository(db);
    final bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(3000000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    await DriftCardRepository(db, ledger).create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(3000000),
        currentDebt: cop(0),
        openingDate: LocalDate(2026, 1, 1),
        statementDay: 30,
        dueDay: 15,
        fee: HandlingFee(
          amount: cop(30000),
          frequency: FeeFrequency.monthly,
          nextChargeDate: LocalDate(2026, 11, 30),
        ),
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    String cat(String name) => cats.firstWhere((c) => c.name == name).id;

    final recurring = DriftRecurringRepository(db, ledger);
    await recurring.create(
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(1500000),
        accountId: bank,
        categoryId: cat('Vivienda'),
        description: 'Arriendo',
        frequency: RecurrenceFrequency.monthly,
        startDate: LocalDate(2026, 12, 5),
      ),
    );
    final gym = await recurring.create(
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(80000),
        accountId: bank,
        categoryId: cat('Vivienda'),
        description: 'Gimnasio',
        frequency: RecurrenceFrequency.monthly,
        startDate: LocalDate(2026, 12, 10),
        priority: RecurringPriority.flexible,
      ),
    );
    await recurring.setPaused(gym, paused: true);
  });
  tearDown(() => db.close());

  Future<void> openRecurring(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(),
          notificationSchedulerProvider.overrideWithValue(notifications),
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
    await tester.tap(find.byKey(const Key('quick-recurring')));
    await tester.pumpAndSettle();
  }

  /// Fila de la tarjeta de totales con su importe.
  void expectTotal(String label, String amount) {
    final row = find.ancestor(of: find.text(label), matching: find.byType(Row));
    expect(
      find.descendant(of: row.first, matching: find.text(amount)),
      findsOneWidget,
      reason: label,
    );
  }

  testWidgets('una regla pausada se abre y se reactiva, y vuelve a sumar', (
    tester,
  ) async {
    await openRecurring(tester);

    // Esenciales: arriendo + cuota de manejo. El gimnasio está en pausa.
    expectTotal('Total recurrentes esenciales', r'$1.530.000');
    expectTotal('Total recurrentes flexibles', r'$0');
    expectTotal('Total de recurrentes', r'$1.530.000');
    expect(find.textContaining('En pausa'), findsOneWidget);

    await tester.tap(find.text('Gimnasio'));
    await tester.pumpAndSettle();
    expect(find.text('Editar recurrente'), findsOneWidget);
    await tester.tap(find.byKey(const Key('resume-rule')));
    await settleBackgroundTasks(tester);

    expect(find.text('Editar recurrente'), findsNothing);
    expect(find.textContaining('En pausa'), findsNothing);
    expectTotal('Total recurrentes flexibles', r'$80.000');
    expectTotal('Total de recurrentes', r'$1.610.000');
  });

  testWidgets('volverla automática: dice la próxima fecha y registra ya lo de '
      'hoy, sin las anteriores (D85)', (tester) async {
    Future<void> add(String name, LocalDate start) => tester.runAsync(() async {
      final balances = await DriftAccountRepository(db).watchBalances().first;
      final cats = await DriftCategoryRepository(db).watchAll().first;
      await DriftRecurringRepository(db, DriftLedgerRepository(db)).create(
        RecurringInput(
          type: TransactionType.expense,
          amount: cop(50000),
          accountId: balances
              .firstWhere((b) => b.account.name == 'Bancolombia')
              .account
              .id,
          categoryId: cats.firstWhere((c) => c.name == 'Vivienda').id,
          description: name,
          frequency: RecurrenceFrequency.monthly,
          startDate: start,
        ),
      );
    });
    await add('Vencido', LocalDate(2026, 11, 1));
    await add('De hoy', LocalDate(2026, 11, 26));
    await openRecurring(tester);

    Future<void> turnOn(String name, {required String next}) async {
      final tile = find.text(name).last;
      await Scrollable.ensureVisible(tester.element(tile), alignment: 0.4);
      await tester.pumpAndSettle();
      await tester.tap(tile);
      await tester.pumpAndSettle();
      final toggle = find.byType(SwitchListTile);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const Key('recurring-next'))).data,
        next,
      );
      await tester.tap(find.text('Guardar cambios'));
      await settleBackgroundTasks(tester);
    }

    await turnOn(
      'Vencido',
      next:
          'Próxima fecha: 1 dic. Las anteriores a hoy no se registran: si '
          'alguna falta, agrégala como un movimiento.',
    );
    await turnOn('De hoy', next: 'Próxima fecha: Hoy.');

    final saved = await tester.runAsync(
      () => DriftLedgerRepository(db).watchTransactions().first,
    );
    expect(saved!.map((t) => '${t.description} ${t.date}'), [
      'De hoy 2026-11-26',
    ]);
    expect(find.text('Por confirmar'), findsNothing);
  });

  testWidgets('al volverla automática y salir enseguida, no queda programado '
      'el aviso de confirmarla (D85)', (tester) async {
    await openRecurring(tester);
    await tester.pump(const Duration(seconds: 3));
    await settleBackgroundTasks(tester);
    bool isPlanned() =>
        notifications.scheduled.any((r) => r.title.endsWith('Arriendo'));
    expect(isPlanned(), isTrue);

    await tester.tap(find.text('Arriendo'));
    await tester.pumpAndSettle();
    final toggle = find.byType(SwitchListTile);
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pump();
    await tester.tap(find.text('Guardar cambios'));
    // Se guarda, pero no pasan los 2 segundos de espera.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(isPlanned(), isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(isPlanned(), isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settleBackgroundTasks(tester);
  });

  testWidgets('se cambia de esencial a flexible y los totales se mueven', (
    tester,
  ) async {
    await openRecurring(tester);

    await tester.tap(find.text('Arriendo'));
    await tester.pumpAndSettle();
    final priority = find.byKey(const Key('recurring-priority'));
    await tester.ensureVisible(priority);
    await tester.tap(
      find.descendant(of: priority, matching: find.text('Flexible')),
    );
    await tester.pumpAndSettle();
    expect(find.text('Lo puedes reducir o quitar si hace falta.'), findsOne);
    await tester.tap(find.text('Guardar cambios'));
    await settleBackgroundTasks(tester);

    // Solo queda esencial la cuota de manejo.
    expectTotal('Total recurrentes esenciales', r'$30.000');
    expectTotal('Total recurrentes flexibles', r'$1.500.000');
    expectTotal('Total de recurrentes', r'$1.530.000');
  });

  testWidgets('las compras a cuotas aparecen en Recurrentes, suman a los '
      'compromisos y abren la tarjeta', (tester) async {
    await tester.runAsync(() async {
      final ledger = DriftLedgerRepository(db);
      final cards = await DriftCardRepository(db, ledger).watchCards().first;
      final cats = await DriftCategoryRepository(db).watchAll().first;
      await ledger.record(
        ExpenseDraft(
          date: LocalDate(2026, 11, 20),
          amount: cop(600000),
          accountId: cards.single.account.id,
          categoryId: cats.firstWhere((c) => c.name == 'Compras').id,
          description: 'Televisor',
          installments: 3,
        ),
      );
    });
    await openRecurring(tester);

    // Por defecto son esenciales.
    expectTotal('Total recurrentes esenciales', r'$1.730.000');
    expectTotal('Total recurrentes flexibles', r'$0');
    expect(
      find.textContaining(r'Incluye $200.000 de cuotas de tarjeta'),
      findsOneWidget,
    );

    final plan = find.text('Televisor');
    await tester.scrollUntilVisible(
      plan,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(
      find.text('Visa · cuota 1 de 3 · vence: 15 dic · Esencial'),
      findsOneWidget,
    );
    await Scrollable.ensureVisible(tester.element(plan), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(plan);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Flexible'));
    await settleBackgroundTasks(tester);
    expect(
      find.text('Visa · cuota 1 de 3 · vence: 15 dic · Flexible'),
      findsOneWidget,
    );

    // De la hoja se pasa a la tarjeta, y volver lleva a Recurrentes.
    await tester.tap(find.text('Ver en la tarjeta'));
    await settleBackgroundTasks(tester);
    expect(find.widgetWithText(AppBar, 'Visa'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settleBackgroundTasks(tester);
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 2000));
    await tester.pumpAndSettle();
    expectTotal('Total recurrentes esenciales', r'$1.530.000');
    expectTotal('Total recurrentes flexibles', r'$200.000');
    expectTotal('Total de recurrentes', r'$1.730.000');
  });

  testWidgets('la cuota de manejo aparece en Recurrentes y abre la tarjeta', (
    tester,
  ) async {
    await openRecurring(tester);

    final fee = find.text('Cuota de manejo · Visa');
    await tester.scrollUntilVisible(
      fee,
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(fee, findsOneWidget);
    expect(find.textContaining('Mensual · Próximo'), findsWidgets);
    // Hasta el final de la lista, para que el botón flotante no la tape.
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -400));
    await tester.pumpAndSettle();

    await tester.tap(fee);
    await settleBackgroundTasks(tester);
    expect(find.widgetWithText(AppBar, 'Visa'), findsOneWidget);

    // Volver lleva a Recurrentes, no al inicio.
    await tester.binding.handlePopRoute();
    await settleBackgroundTasks(tester);
    expect(find.widgetWithText(AppBar, 'Recurrentes'), findsOneWidget);
  });

  testWidgets('D104: un recurrente se cobra en la tarjeta débito de su '
      'cuenta, y el resumen lo separa', (tester) async {
    late String debit;
    await tester.runAsync(() async {
      final balances = await DriftAccountRepository(db).watchBalances().first;
      debit = await DriftDebitCardRepository(db).create(
        DebitCardInput(
          accountId: balances
              .firstWhere((b) => b.account.name == 'Bancolombia')
              .account
              .id,
          name: 'Débito',
          lastDigits: '1234',
        ),
      );
    });
    await openRecurring(tester);

    final tile = find.text('Arriendo').last;
    await Scrollable.ensureVisible(tester.element(tile), alignment: 0.4);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
    final chip = find.byKey(Key('recurring-card-$debit'));
    await tester.ensureVisible(chip);
    await tester.pumpAndSettle();
    expect(find.text('Se cobra en'), findsOneWidget);
    await tester.tap(chip);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar cambios'));
    await settleBackgroundTasks(tester);

    final rule = (await tester.runAsync(
      () => DriftRecurringRepository(
        db,
        DriftLedgerRepository(db),
      ).watchRules().first,
    ))!.firstWhere((r) => r.description == 'Arriendo');
    expect(rule.debitCardId, debit);
    expect(rule.debitCardLabel, 'Débito ••1234');
    // La lista dice con qué se cobra.
    expect(find.text('Débito ••1234'), findsWidgets);

    // El resumen: la tarjeta débito y la de crédito, cada una con lo suyo.
    final payer = find.byKey(Key('payer-$debit'));
    await tester.scrollUntilVisible(
      payer,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: payer, matching: find.text(r'$1.500.000')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: payer, matching: find.text('Débito · 1 compromiso')),
      findsOneWidget,
    );
    expect(find.text('Crédito · 1 compromiso'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

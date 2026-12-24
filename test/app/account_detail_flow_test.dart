import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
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
import 'package:finanzas_app/features/accounts/presentation/account_editor.dart';
import 'package:finanzas_app/features/transactions/presentation/transaction_editor.dart';
import 'package:finanzas_app/features/transactions/presentation/transaction_tile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

/// La pantalla de una cuenta (D90).
void main() {
  late AppDatabase db;
  late String bancolombia;
  late String visa;
  late String debit;

  setUp(() async {
    db = createTestDatabase();
    final accounts = DriftAccountRepository(db);
    bancolombia = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    final nequi = await accounts.create(
      AccountInput(
        name: 'Nequi',
        kind: AccountKind.wallet,
        currencyCode: 'COP',
        openingBalance: cop(80000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    visa = await DriftCardRepository(db, DriftLedgerRepository(db)).create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(5000000),
        currentDebt: cop(0),
        openingDate: LocalDate(2026, 1, 1),
        statementDay: 30,
        dueDay: 15,
      ),
    );
    debit = await DriftDebitCardRepository(db).create(
      DebitCardInput(
        accountId: bancolombia,
        name: 'Débito Bancolombia',
        lastDigits: '1234',
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    String cat(String name) => cats.firstWhere((c) => c.name == name).id;
    final ledger = DriftLedgerRepository(db);
    await ledger.record(
      IncomeDraft(
        date: LocalDate(2026, 11, 1),
        amount: cop(3000000),
        accountId: bancolombia,
        categoryId: cat('Trabajo'),
        description: 'Salario',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: today,
        amount: cop(50000),
        accountId: bancolombia,
        categoryId: cat('Alimentación'),
        description: 'Almuerzo',
        debitCardId: debit,
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: LocalDate(2026, 11, 20),
        amount: cop(200000),
        accountId: bancolombia,
        categoryId: cat('Alimentación'),
        description: 'Mercado',
      ),
    );
    await ledger.record(
      TransferDraft(
        date: LocalDate(2026, 11, 10),
        amount: cop(500000),
        fromAccountId: bancolombia,
        toAccountId: nequi,
        description: 'A Nequi',
      ),
    );
    // Del mes pasado y de otra cuenta: no cuentan en "este mes".
    await ledger.record(
      ExpenseDraft(
        date: LocalDate(2026, 10, 15),
        amount: cop(70000),
        accountId: bancolombia,
        categoryId: cat('Alimentación'),
        description: 'Octubre',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: today,
        amount: cop(45000),
        accountId: nequi,
        categoryId: cat('Entretenimiento'),
        description: 'Cine',
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> pumpApp(WidgetTester tester) async {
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

  Future<void> go(WidgetTester tester, String route) async {
    ProviderScope.containerOf(tester.element(find.byType(FinanzasApp)))
        .read(routerProvider)
        .go(route);
    await settleBackgroundTasks(tester);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settleBackgroundTasks(tester);
  }

  String text(WidgetTester tester, Key key) => tester
      .widgetList<Text>(
        find.descendant(
          of: find.byKey(key),
          matching: find.byType(Text),
          matchRoot: true,
        ),
      )
      .map((t) => t.data ?? t.textSpan?.toPlainText() ?? '')
      .join(' ');

  List<String?> shown(WidgetTester tester) => tester
      .widgetList<TransactionTile>(find.byType(TransactionTile))
      .map((t) => t.tx.description)
      .toList();

  testWidgets('al tocar una cuenta en Cuentas se abre su pantalla: saldo, '
      'lo del mes y su tarjeta débito', (tester) async {
    await pumpApp(tester);
    await go(tester, Routes.accounts);
    await tester.tap(find.text('Bancolombia'));
    await settleBackgroundTasks(tester);

    expect(find.byKey(const Key('account-hero')), findsOneWidget);
    // 1.000.000 + 3.000.000 − 50.000 − 200.000 − 500.000 − 70.000
    expect(text(tester, const Key('account-balance')), contains('3.180.000'));
    expect(text(tester, const Key('account-inflow')), contains('3.000.000'));
    // 50.000 + 200.000 + 500.000: la transferencia sí sale de la cuenta.
    expect(text(tester, const Key('account-outflow')), contains('750.000'));
    // Pero no es un gasto.
    expect(
      text(tester, const Key('account-breakdown')),
      allOf(contains('ingresos \$3.000.000'), contains('gastos \$250.000')),
    );
    expect(find.text('Débito Bancolombia ••1234'), findsOneWidget);
    // TalkBack lee la tarjeta sola, sin el título de la sección.
    final semantics = tester.ensureSemantics();
    expect(
      tester.getSemantics(find.text('Débito Bancolombia ••1234')).label,
      isNot(contains('Tarjetas débito')),
    );
    semantics.dispose();
    // Dentro de la cuenta, la transferencia dice que salió.
    final transfer = find.ancestor(
      of: find.text('A Nequi'),
      matching: find.byType(TransactionTile),
    );
    await tester.ensureVisible(transfer);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: transfer, matching: find.text(r'-$500.000')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('filtros: entradas, salidas y los de una tarjeta', (
    tester,
  ) async {
    await pumpApp(tester);
    await go(tester, Routes.account(bancolombia));
    expect(shown(tester), [
      'Almuerzo',
      'Mercado',
      'A Nequi',
      'Salario',
    ], reason: 'del más reciente al más antiguo, sin los de otras cuentas');
    // El de octubre, más abajo, bajo su mes.
    await tester.scrollUntilVisible(
      find.text('Octubre'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Octubre 2026'), findsOneWidget);
    expect(find.text('Cine'), findsNothing);

    await tapVisible(tester, find.text('Entradas'));
    expect(shown(tester), ['Salario']);

    await tapVisible(tester, find.text('Salidas'));
    expect(shown(tester).take(3), ['Almuerzo', 'Mercado', 'A Nequi']);
    expect(shown(tester), isNot(contains('Salario')));

    await tapVisible(tester, find.text('Todos'));
    await tapVisible(tester, find.text('Débito Bancolombia ••1234'));
    expect(shown(tester), ['Almuerzo']);
    expect(find.text('Mostrando sus movimientos'), findsOneWidget);
    expect(
      find.text('Movimientos de Débito Bancolombia ••1234'),
      findsOneWidget,
    );

    // Tocarla otra vez quita el filtro.
    await tapVisible(tester, find.text('Débito Bancolombia ••1234'));
    expect(
      find.descendant(
        of: find.byKey(const Key('account-movements-title')),
        matching: find.text('Movimientos'),
      ),
      findsOneWidget,
    );
    // "Ver todos" también lo quita.
    await tapVisible(tester, find.text('Débito Bancolombia ••1234'));
    await tapVisible(tester, find.byKey(const Key('account-clear-card')));
    expect(
      find.descendant(
        of: find.byKey(const Key('account-movements-title')),
        matching: find.text('Movimientos'),
      ),
      findsOneWidget,
    );
    expect(shown(tester).take(4), [
      'Almuerzo',
      'Mercado',
      'A Nequi',
      'Salario',
    ]);
  });

  testWidgets('"Editar" abre el editor de siempre y "Gasto" registra con '
      'esta cuenta', (tester) async {
    await pumpApp(tester);
    await go(tester, Routes.account(bancolombia));
    await tester.tap(find.byKey(const Key('account-edit')));
    await settleBackgroundTasks(tester);
    expect(find.byType(AccountEditor), findsOneWidget);
    Navigator.of(tester.element(find.byType(AccountEditor))).pop();
    await settleBackgroundTasks(tester);

    await tapVisible(tester, find.byKey(const Key('account-add-expense')));
    final editor = tester.widget<TransactionEditor>(
      find.byType(TransactionEditor),
    );
    expect(editor.initialType, TransactionType.expense);
    expect(editor.initialAccountId, bancolombia);
  });

  testWidgets('una tarjeta de crédito o una cuenta que no existe no se '
      'muestran aquí', (tester) async {
    await pumpApp(tester);
    await go(tester, Routes.account(visa));
    expect(find.text('La cuenta no existe.'), findsOneWidget);
    await go(tester, Routes.account('no-existe'));
    expect(find.text('La cuenta no existe.'), findsOneWidget);
  });

  testWidgets('D104: el bolsillo de una tarjeta aparte y los pagos '
      'recurrentes de la cuenta', (tester) async {
    late String pocketCard;
    await tester.runAsync(() async {
      final cards = DriftDebitCardRepository(db);
      // Una tarjeta nueva, sin pagos: su bolsillo no depende del reloj.
      pocketCard = await cards.create(
        DebitCardInput(
          accountId: bancolombia,
          name: 'Débito compras',
          lastDigits: '9876',
        ),
      );
      await cards.setSeparate(pocketCard, separate: true);
      await cards.movePocket(pocketCard, cop(100000), toCard: true);
      final cats = await DriftCategoryRepository(db).watchAll().first;
      final food = cats.firstWhere((c) => c.name == 'Alimentación').id;
      final recurring = DriftRecurringRepository(db, DriftLedgerRepository(db));
      RecurringInput rule(String name, int pesos, {String? card, String? to}) =>
          RecurringInput(
            type: TransactionType.expense,
            amount: cop(pesos),
            accountId: to ?? bancolombia,
            categoryId: food,
            description: name,
            frequency: RecurrenceFrequency.monthly,
            startDate: LocalDate(2026, 12, 5),
            debitCardId: card,
          );
      await recurring.create(rule('Arriendo', 1500000), today: today);
      await recurring.create(rule('Netflix', 45000, card: debit), today: today);
      await recurring.create(rule('Gimnasio', 90000, to: visa), today: today);
    });
    await pumpApp(tester);
    await go(tester, Routes.account(bancolombia));

    // El saldo no cambia; solo se reparte.
    expect(text(tester, const Key('account-balance')), contains('3.180.000'));
    expect(
      text(tester, const Key('account-available')),
      allOf(contains('Disponible \$3.080.000'), contains('\$100.000')),
    );
    expect(text(tester, Key('pocket-$pocketCard')), contains('100.000'));

    final section = find.byKey(const Key('account-recurring'));
    await tester.ensureVisible(section);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: section, matching: find.text('Arriendo')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: section, matching: find.text('Netflix')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: section,
        matching: find.text('Débito · Débito Bancolombia ••1234'),
      ),
      findsOneWidget,
    );
    // Lo de la tarjeta de crédito no es de esta cuenta.
    expect(find.text('Gimnasio'), findsNothing);

    // Pasar más de lo disponible no se permite.
    await tapVisible(tester, find.byKey(Key('pocket-in-$pocketCard')));
    await tester.enterText(find.byKey(const Key('pocket-amount')), '9000000');
    await tester.tap(find.byKey(const Key('pocket-save')));
    await settleBackgroundTasks(tester);
    expect(find.textContaining('disponibles en la cuenta'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pocket-amount')), '50000');
    await tester.tap(find.byKey(const Key('pocket-save')));
    await settleBackgroundTasks(tester);

    expect(find.byKey(const Key('pocket-save')), findsNothing);
    expect(text(tester, Key('pocket-$pocketCard')), contains('150.000'));
    // La lista se construye a medida: se vuelve arriba para ver el saldo.
    await tester.scrollUntilVisible(
      find.byKey(const Key('account-available')),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      text(tester, const Key('account-available')),
      contains('Disponible \$3.030.000'),
    );
    expect(text(tester, const Key('account-balance')), contains('3.180.000'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('D104: sin tarjetas aparte, la cuenta se ve como siempre', (
    tester,
  ) async {
    await pumpApp(tester);
    await go(tester, Routes.account(bancolombia));
    expect(find.byKey(const Key('account-available')), findsNothing);
    expect(find.byKey(const Key('account-recurring')), findsNothing);
    expect(find.byKey(Key('pocket-in-$debit')), findsNothing);
  });
}

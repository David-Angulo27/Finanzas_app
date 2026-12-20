import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debit_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/emoji_finder.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

void main() {
  late AppDatabase db;
  late String bancolombia;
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
      ExpenseDraft(
        date: today,
        amount: cop(50000),
        accountId: bancolombia,
        categoryId: cat('Alimentación'),
        description: 'Almuerzo restaurante',
        debitCardId: debit,
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: today.addDays(-1),
        amount: cop(45000),
        accountId: nequi,
        categoryId: cat('Entretenimiento'),
        description: 'Netflix',
      ),
    );
    await ledger.record(
      IncomeDraft(
        date: today.addDays(-2),
        amount: cop(200000),
        accountId: bancolombia,
        categoryId: cat('Trabajo'),
        description: 'Pago de Juan',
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

  /// Lee de la base de datos fuera del reloj simulado de la prueba (dentro
  /// de él, las consultas de Drift no avanzan).
  Future<TransactionView> txNamed(
    WidgetTester tester,
    String description,
  ) async {
    final txs = await tester.runAsync(
      () => DriftLedgerRepository(db).watchTransactions().first,
    );
    return txs!.firstWhere((t) => t.description == description);
  }

  Future<void> openHistory(WidgetTester tester) async {
    await tester.tap(find.text('Movimientos').last);
    await tester.pumpAndSettle();
  }

  testWidgets('Inicio: bancos, billeteras y efectivo por separado, y "Pagado '
      'con" en los últimos movimientos', (tester) async {
    await pumpHome(tester);

    // Bancolombia 1.000.000 − 50.000 + 200.000 = 1.150.000 · Nequi 35.000.
    expect(find.text(r'$1.185.000'), findsOneWidget); // total disponible
    Finder figure(String bucket, String amount) => find.descendant(
      of: find.byKey(Key('bucket-$bucket')),
      matching: find.text(amount),
    );
    expect(figure('banks', r'$1.150.000'), findsOneWidget);
    expect(figure('wallets', r'$35.000'), findsOneWidget);
    expect(figure('cash', r'$0'), findsOneWidget);

    // En cada movimiento: con qué se pagó o dónde se recibió.
    await openHistory(tester);
    expect(
      find.textContaining('Pagado con Débito Bancolombia ••1234'),
      findsOneWidget,
    );
    expect(find.textContaining('Pagado con Nequi'), findsOneWidget);
    expect(find.textContaining('Recibido en Bancolombia'), findsOneWidget);
  });

  testWidgets('historial: búsqueda sin tildes combinada con filtros', (
    tester,
  ) async {
    await pumpHome(tester);
    await openHistory(tester);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Almuerzo restaurante'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('history-search')), 'netflix');
    await tester.pumpAndSettle();
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Almuerzo restaurante'), findsNothing);
    expect(find.text('1 movimiento'), findsOneWidget);
    expect(find.text(r'Gastos $45.000'), findsOneWidget);

    await tester.enterText(
      find.byKey(const Key('history-search')),
      'bancolombia',
    );
    await tester.pumpAndSettle();
    expect(find.text('2 movimientos'), findsOneWidget);

    // + filtro Tipo = Gasto → solo el almuerzo.
    await tester.tap(find.text('Tipo'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Gasto'));
    await tester.tap(find.text('Aplicar'));
    await tester.pumpAndSettle();
    expect(find.text('1 movimiento'), findsOneWidget);
    expect(find.text('Almuerzo restaurante'), findsOneWidget);
    expect(find.text('Pago de Juan'), findsNothing);

    await tester.tap(find.text('Limpiar'));
    await tester.pumpAndSettle();
    expect(find.text('Pago de Juan'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
  });

  testWidgets('sin resultados ofrece quitar la búsqueda', (tester) async {
    await pumpHome(tester);
    await openHistory(tester);
    await tester.enterText(find.byKey(const Key('history-search')), 'xyz');
    await tester.pumpAndSettle();
    expect(find.text('Sin resultados'), findsOneWidget);
    await tester.tap(find.text('Quitar búsqueda y filtros'));
    await tester.pumpAndSettle();
    expect(find.text('Netflix'), findsOneWidget);
  });

  testWidgets('edición rápida: \$50.000 → \$45.000 en un paso, con '
      'Deshacer', (tester) async {
    await pumpHome(tester);
    await openHistory(tester);

    await tester.longPress(find.text('Almuerzo restaurante'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar importe'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('quick-amount')), '45000');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    expect(find.text(r'Importe: $50.000 → $45.000'), findsOneWidget);
    var tx = await txNamed(tester, 'Almuerzo restaurante');
    expect(tx.amount, cop(45000));
    // La tarjeta débito se conserva.
    expect(tx.debitCardId, debit);

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    tx = await txNamed(tester, 'Almuerzo restaurante');
    expect(tx.amount, cop(50000));
  });

  testWidgets('edición rápida: cambiar la categoría', (tester) async {
    await pumpHome(tester);
    await openHistory(tester);

    await tester.longPress(find.text('Netflix'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cambiar categoría'));
    await tester.pumpAndSettle();
    await tester.tap(findEmojiText('🍽️ Alimentación'));
    await tester.pumpAndSettle();

    expect(findEmojiText('Categoría: 🍽️ Alimentación'), findsOneWidget);
    final tx = await txNamed(tester, 'Netflix');
    expect(tx.categoryName, 'Alimentación');
  });

  testWidgets('registrar un gasto con la tarjeta débito: se recuerda la '
      'última usada en esa cuenta', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();

    // La última vez se pagó desde Bancolombia con la débito: viene elegida.
    expect(find.text('Medio de pago'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, 'Débito Bancolombia ••1234'),
    );
    expect(chip.selected, isTrue);
    // El chulo se dibujaría encima del ícono de la tarjeta.
    expect(chip.showCheckmark, isFalse);

    await tester.enterText(find.byKey(const Key('amount')), '12000');
    await tester.enterText(find.byKey(const Key('description')), 'Taxi');
    await tester.tap(findEmojiText('🚌 Transporte'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    final tx = await txNamed(tester, 'Taxi');
    expect(tx.debitCardId, debit);
    expect(tx.mainLine.accountId, bancolombia);
  });
}

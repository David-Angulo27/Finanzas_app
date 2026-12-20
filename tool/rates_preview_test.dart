// Genera imágenes de las pantallas de divisas, cuotas y tasas con datos
// inventados (D67). No es parte de la suite de pruebas:
//   flutter test tool/rates_preview_test.dart --dart-define=OUT=<carpeta>
// Opcional: --dart-define=DARK=true
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/exchange_rate.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_budget_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/data/repositories/drift_rates_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_notifications.dart';
import '../test/helpers/fake_security.dart';
import '../test/helpers/home_scroll.dart';
import '../test/helpers/settle.dart';
import '../test/helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int m, int day) => LocalDate(2026, m, day);

// Fuentes reales (Roboto e íconos) que trae el SDK de Flutter.
String get _fonts => [
  Platform.environment['FLUTTER_ROOT']!,
  'bin',
  'cache',
  'artifacts',
  'material_fonts',
].join(Platform.pathSeparator);

Future<void> _loadFonts() async {
  Future<ByteData> read(String name) async => ByteData.sublistView(
    await File('$_fonts${Platform.pathSeparator}$name').readAsBytes(),
  );
  final roboto = FontLoader('Roboto');
  for (final f in [
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
    'roboto-black.ttf',
  ]) {
    roboto.addFont(read(f));
  }
  await roboto.load();
  // La tipografía de la app (D80).
  final jakarta = FontLoader('PlusJakartaSans');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    jakarta.addFont(
      File('assets/fonts/PlusJakartaSans-$w.ttf')
          .readAsBytes()
          .then(ByteData.sublistView),
    );
  }
  await jakarta.load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(read('materialicons-regular.otf'))).load();
}

void main() {
  late AppDatabase db;

  Future<void> seed(ThemePreference theme) async {
    final ledger = DriftLedgerRepository(db);
    final bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: d(8, 1),
      ),
    );
    final visa = await DriftCardRepository(db, ledger).create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(5000000),
        currentDebt: cop(0),
        openingDate: d(8, 1),
        statementDay: 30,
        dueDay: 15,
        fee: HandlingFee(
          amount: cop(30000),
          frequency: FeeFrequency.monthly,
          nextChargeDate: d(11, 30),
        ),
      ),
    );
    final cats = {
      for (final c in await DriftCategoryRepository(db).watchAll().first)
        c.name: c.id,
    };
    await ledger.record(
      IncomeDraft(
        date: d(11, 1),
        amount: cop(3000000),
        accountId: bank,
        categoryId: cats['Trabajo']!,
        description: 'Salario de noviembre',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: d(11, 3),
        amount: cop(200000),
        accountId: bank,
        categoryId: cats['Alimentación']!,
        description: 'Mercado del mes en el supermercado',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: d(11, 5),
        amount: cop(600000),
        accountId: visa,
        categoryId: cats['Compras']!,
        installments: 3,
        terms: const InstallmentTerms(
          rate: InterestRate(18500, InterestBasis.monthly),
          fromNumber: 2,
          note: 'El primer mes es sin intereses',
        ),
        description: 'Televisor',
      ),
    );
    await DriftBudgetRepository(db).create(
      BudgetInput(categoryId: cats['Alimentación']!, limit: cop(500000)),
    );
    await DriftRecurringRepository(db, ledger).create(
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(45000),
        accountId: bank,
        categoryId: cats['Entretenimiento']!,
        description: 'Música',
        frequency: RecurrenceFrequency.monthly,
        startDate: d(12, 5),
        priority: RecurringPriority.flexible,
      ),
    );
    final profile = DriftProfileRepository(db);
    await profile.completeOnboarding(displayName: 'Ana');
    await profile.updateThemePreference(theme);
  }

  testWidgets('pantallas de la app', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    const width = int.fromEnvironment('W', defaultValue: 393);
    const height = int.fromEnvironment('H', defaultValue: 873);
    const dark = bool.fromEnvironment('DARK');
    // Sombras de verdad (en las pruebas se pintan como un borde negro).
    debugDisableShadows = false;
    db = createTestDatabase();
    addTearDown(() => db.close());
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(width * 2.0, height * 2.0);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 64, bottom: 32);
    tester.view.viewPadding = const FakeViewPadding(top: 64, bottom: 32);
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => seed(dark ? ThemePreference.dark : ThemePreference.light),
    );
    await tester.runAsync(() async {
      final rates = DriftRatesRepository(db);
      for (final text in ['4.050', '4.120,5']) {
        await rates.saveExchangeRate(
          ExchangeRate.tryParse(text, 'USD', 'COP')!,
        );
      }
      await rates.saveInterestRate(
        const InterestRate(256200, InterestBasis.annual),
      );
    });

    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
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
      ),
    );

    Future<void> shot(String name) => tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png')
          .writeAsBytes(png!.buffer.asUint8List(), flush: true);
    });
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> show(Finder finder) async {
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
      await tester.pumpAndSettle();
    }

    // La entrada: deja pasar la presentación de marca y para a mitad del
    // conteo.
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);

    final router = GoRouter.of(tester.element(find.byType(Scaffold).last));
    router.go(Routes.rates);
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
    await tester.pumpAndSettle();
    await shot('1-tasas');
    router.go(Routes.recurring);
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
    await tester.pumpAndSettle();
    await shot('0-recurrentes');
    await tester.drag(
      find.byType(Scrollable).hitTestable().last,
      const Offset(0, -900),
    );
    await tester.pumpAndSettle();
    await shot('0-recurrentes-abajo');
    await tap(find.text('Televisor'));
    await shot('0-recurrentes-hoja');
    Navigator.of(tester.element(find.text('Ver en la tarjeta'))).pop();
    await tester.pumpAndSettle();
    router.go(Routes.home);
    await tester.pumpAndSettle();
    final visa = find.text('Visa');
    await showOnHome(tester, visa);
    await tap(visa.first);
    await settleBackgroundTasks(tester);
    await tester.pumpAndSettle();
    await shot('2-tarjeta');
    final plan = find.textContaining('0/3 cuotas');
    await show(plan);
    await tap(plan);
    await shot('3-cuotas');
    await tap(find.textContaining('desde la cuota 2'));
    await shot('4-intereses');
    Navigator.of(tester.element(find.text('Guardar cambios'))).pop();
    await tester.pumpAndSettle();
    await show(find.text('Pagar'));
    await tap(find.text('Pagar'));
    await shot('5-pago');
    Navigator.of(tester.element(find.text('Registrar pago'))).pop();
    await tester.pumpAndSettle();
    await show(find.text('Compra'));
    await tap(find.text('Compra'));
    await tap(find.byKey(const Key('currency-selector')));
    await shot('6-moneda');
    await tap(find.textContaining('USD ·').last);
    await tester.enterText(find.byKey(const Key('amount')), '300');
    await tester.pumpAndSettle();
    await shot('7-compra');
    await show(find.byKey(const Key('installments')));
    await tester.enterText(
      find.byKey(const Key('installments')).hitTestable(),
      '6',
    );
    await tester.pumpAndSettle();
    await show(find.text('Con interés'));
    await tap(find.text('Con interés'));
    await tester.enterText(find.byKey(const Key('terms-rate')), '1,85');
    await tester.pumpAndSettle();
    await show(find.byKey(const Key('terms-estimate')));
    await shot('8-cuotas-interes');
    debugDisableShadows = true;
  });
}

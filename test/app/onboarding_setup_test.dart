import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/features/onboarding/presentation/onboarding_hero.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

/// Configuración inicial dentro del recorrido (D95): monedas, cuentas y el
/// aviso de Inicio para quien la omitió.
void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  final next = find.byKey(const Key('onboarding-next'));

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(accountMode: AccountMode.local),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> goTo(WidgetTester tester, String title) async {
    for (
      var i = 0;
      i < OnboardingSteps.count && find.text(title).evaluate().isEmpty;
      i++
    ) {
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    expect(find.text(title), findsOneWidget);
  }

  Future<({String main, String cash})> currencies(WidgetTester tester) async {
    final result = await tester.runAsync(() async {
      final profile = await db.select(db.userProfileTable).getSingle();
      final cash = await (db.select(
        db.accountTable,
      )..where((a) => a.name.equals('Efectivo'))).getSingle();
      return (main: profile.mainCurrencyCode, cash: cash.currencyCode);
    });
    return result!;
  }

  testWidgets('elegir una moneda cambia la principal y la del Efectivo sin '
      'usar', (tester) async {
    await pumpApp(tester);
    await goTo(tester, 'Tus monedas');
    expect(await currencies(tester), (main: 'COP', cash: 'COP'));

    await tap(tester, find.byKey(const Key('setup-currency-USD')));
    expect(await currencies(tester), (main: 'USD', cash: 'USD'));

    // Y de vuelta.
    await tap(tester, find.byKey(const Key('setup-currency-COP')));
    expect(await currencies(tester), (main: 'COP', cash: 'COP'));
  });

  testWidgets('un Efectivo con saldo conserva su moneda', (tester) async {
    await fundCash(db, 50000);
    await pumpApp(tester);
    await goTo(tester, 'Tus monedas');
    await tap(tester, find.byKey(const Key('setup-currency-EUR')));
    expect(await currencies(tester), (main: 'EUR', cash: 'COP'));
  });

  testWidgets('"Ver las monedas" abre el selector con buscador', (
    tester,
  ) async {
    await pumpApp(tester);
    await goTo(tester, 'Tus monedas');
    await tap(tester, find.byKey(const Key('setup-more-currencies')));
    expect(find.byKey(const Key('currency-search')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('currency-search')), 'MXN');
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('currency-option-MXN')));
    expect((await currencies(tester)).main, 'MXN');
  });

  testWidgets('el paso de cuentas avisa que no se conecta con el banco y abre '
      'los editores de siempre', (tester) async {
    await pumpApp(tester);
    await goTo(tester, 'Tus cuentas y saldos');
    expect(find.byKey(const Key('setup-bank-notice')), findsOneWidget);
    expect(find.textContaining('no se conecta con tu banco'), findsOneWidget);
    expect(find.text('Efectivo'), findsWidgets);

    await tap(tester, find.byKey(const Key('setup-add-account')));
    expect(find.text('Nueva cuenta'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tap(tester, find.byKey(const Key('setup-add-card')));
    expect(find.text('Nueva tarjeta de crédito'), findsOneWidget);
  });

  testWidgets('quien omitió las cuentas ve "Termina de configurar" en Inicio, '
      'y se va al tener saldo', (tester) async {
    await pumpApp(tester);
    await skipOnboarding(tester);
    final card = find.byKey(const Key('home-setup-pending'));
    expect(card, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tap(tester, find.byKey(const Key('home-setup-add-account')));
    expect(find.text('Nueva cuenta'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tester.runAsync(() => fundCash(db, 20000));
    await tester.pumpAndSettle();
    expect(card, findsNothing);
  });

  testWidgets('quien ya tiene saldo no ve el aviso', (tester) async {
    await fundCash(db, 50000);
    await pumpApp(tester);
    await skipOnboarding(tester);
    expect(find.byKey(const Key('home-setup-pending')), findsNothing);
  });
}

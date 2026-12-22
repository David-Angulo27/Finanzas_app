import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
    await fundCash(db, 50000);
  });
  tearDown(() => db.close());

  Future<void> pumpHome(
    WidgetTester tester, {
    Size size = const Size(1080, 2400),
  }) async {
    tester.view.physicalSize = size;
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
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
  }

  Finder pill() => find.byKey(const Key('home-currency'));

  testWidgets('Inicio muestra la moneda principal con su bandera (D94)', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(
      find.descendant(of: pill(), matching: find.text('🇨🇴')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: pill(), matching: find.text('COP')),
      findsOneWidget,
    );
    // El logo, la campana y el perfil siguen ahí.
    expect(find.text('Hoymoni'), findsOneWidget);
    expect(find.byKey(const Key('home-avatar')), findsOneWidget);
    // El lector de pantalla dice el nombre, no la bandera.
    expect(
      find.bySemanticsLabel('Moneda principal: Peso colombiano'),
      findsOneWidget,
    );
  });

  testWidgets('al tocarla se cambia, sin tocar ningún movimiento', (
    tester,
  ) async {
    await pumpHome(tester);
    Future<int> rows() async =>
        (await tester.runAsync(() => db.select(db.entryTable).get()))!.length;
    final before = await rows();

    await tester.tap(pill());
    await tester.pumpAndSettle();
    expect(find.text('Moneda principal'), findsWidgets);
    expect(find.textContaining('Tus movimientos no cambian'), findsOneWidget);
    await tester.tap(find.byKey(const Key('currency-option-USD')));
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: pill(), matching: find.text('USD')),
      findsOneWidget,
    );
    final profile = await tester.runAsync(
      () => db.select(db.userProfileTable).getSingle(),
    );
    expect(profile!.mainCurrencyCode, 'USD');
    expect(await rows(), before);
  });

  testWidgets('cabe en un teléfono angosto', (tester) async {
    // 1080 / 2.5 = 432; 800 / 2.5 = 320 de ancho.
    await pumpHome(tester, size: const Size(800, 1800));
    expect(pill(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

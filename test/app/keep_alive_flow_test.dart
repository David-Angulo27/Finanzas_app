import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/features/capture/phone_brand.dart';
import 'package:finanzas_app/features/capture/presentation/auto_capture_page.dart';
import 'package:finanzas_app/features/capture/presentation/keep_alive_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late FakeCaptureBridge bridge;

  setUp(() {
    db = createTestDatabase();
    bridge = FakeCaptureBridge(allowed: true)..smsAllowed = true;
  });
  tearDown(() => db.close());

  final guide = find.byType(KeepAlivePage);
  final battery = find.text('Abrir ajustes de batería');

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settleBackgroundTasks(tester);
  }

  Future<void> openSettings(WidgetTester tester) async {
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
          captureBridgeProvider.overrideWithValue(bridge),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(routerProvider)
        .go(Routes.capture);
    await tester.pumpAndSettle();
    expect(find.byType(AutoCapturePage), findsOneWidget);
  }

  /// Enciende la captura: los SMS y Google Wallet.
  Future<void> turnOn(WidgetTester tester) async {
    await tap(tester, find.byKey(const Key('capture-enabled')));
    for (
      var i = 0;
      i < 2 && find.text('Aceptar y continuar').evaluate().isNotEmpty;
      i++
    ) {
      await tap(tester, find.text('Aceptar y continuar'));
    }
  }

  test('reconoce la marca por lo que dice Android', () {
    for (final (maker, brand) in [
      ('Xiaomi Redmi', PhoneBrand.xiaomi),
      ('Xiaomi POCO', PhoneBrand.xiaomi),
      ('samsung samsung', PhoneBrand.samsung),
      ('HUAWEI HUAWEI', PhoneBrand.huawei),
      ('HONOR HONOR', PhoneBrand.huawei),
      ('OPPO OPPO', PhoneBrand.oppo),
      ('realme realme', PhoneBrand.oppo),
      ('vivo vivo', PhoneBrand.vivo),
      ('motorola motorola', PhoneBrand.motorola),
      ('Google google', PhoneBrand.other),
      ('', PhoneBrand.other),
    ]) {
      expect(PhoneBrand.of(maker), brand, reason: maker);
    }
  });

  testWidgets('al encender la captura explica cómo dejarla activa', (
    tester,
  ) async {
    bridge
      ..phone = (maker: 'Xiaomi POCO', batteryFree: false)
      ..autoStart = false;
    await openSettings(tester);
    await turnOn(tester);
    expect(guide, findsOneWidget);
    // Los nombres que se vieron en un Xiaomi con Android 16 (HyperOS 3).
    expect(
      find.textContaining('"Permitir uso en segundo plano"'),
      findsOneWidget,
    );
    expect(find.textContaining('"Energía"'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.textContaining('Xiaomi, Redmi y POCO'),
      100,
      scrollable: find.descendant(of: guide, matching: find.byType(Scrollable)),
    );

    await tap(tester, battery);
    expect(bridge.batteryOpened, 1);
    expect(find.textContaining('no tiene restricciones'), findsOneWidget);
    await tap(tester, find.text('Abrir Autoinicio'));
    expect(bridge.autoStart, isTrue);
    expect(find.textContaining('la deja arrancar sola'), findsOneWidget);

    await tap(tester, find.text('Entendido'));
    expect(guide, findsNothing);

    // Todo quedó bien: al encenderla otra vez no se repite.
    await tap(tester, find.byKey(const Key('capture-enabled')));
    await turnOn(tester);
    expect(bridge.sms, isTrue);
    expect(guide, findsNothing);
  });

  testWidgets('sin la pantalla de batería, quedan los pasos de la marca', (
    tester,
  ) async {
    bridge
      ..phone = (maker: 'samsung samsung', batteryFree: false)
      ..hasBatteryScreen = false;
    await openSettings(tester);
    await turnOn(tester);
    await tap(tester, battery);
    expect(battery, findsNothing);
    expect(find.textContaining('no tiene esa pantalla'), findsOneWidget);
    expect(find.textContaining('Hoymoni › Batería'), findsOneWidget);
    expect(find.textContaining('nunca se suspenden'), findsOneWidget);
  });

  testWidgets('sin encenderla no sale, y siempre se puede volver a ver', (
    tester,
  ) async {
    bridge
      ..allowed = false
      ..smsAllowed = false
      ..phone = (maker: 'motorola motorola', batteryFree: false);
    await openSettings(tester);
    await tap(tester, find.byKey(const Key('capture-enabled')));
    await tap(tester, find.text('Ahora no'));
    await tap(tester, find.text('Ahora no'));
    expect(guide, findsNothing);

    await tester.scrollUntilVisible(
      find.byKey(const Key('capture-keep-alive')),
      200,
      scrollable: find
          .descendant(
            of: find.byType(AutoCapturePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tap(tester, find.byKey(const Key('capture-keep-alive')));
    expect(guide, findsOneWidget);
    // Motorola no impide que arranque sola.
    expect(find.text('Permitir que arranque sola'), findsNothing);
  });

  testWidgets('explica qué hacer con los mensajes por chat y WhatsApp', (
    tester,
  ) async {
    await openSettings(tester);
    final note = find.byKey(const Key('capture-chat-messages'));
    await tester.scrollUntilVisible(
      note,
      200,
      scrollable: find
          .descendant(
            of: find.byType(AutoCapturePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(
      find.textContaining('por chat (RCS) o por WhatsApp'),
      findsOneWidget,
    );
    await tap(tester, find.text('Pegar un mensaje'));
    expect(find.byType(TextField), findsOneWidget);
  });
}

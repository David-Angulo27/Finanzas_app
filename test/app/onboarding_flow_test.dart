import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/app/theme/look_palette.dart';
import 'package:finanzas_app/app/theme/onboarding_palette.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/table_file.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/features/onboarding/presentation/onboarding_features.dart';
import 'package:finanzas_app/features/onboarding/presentation/onboarding_hero.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_3d.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late MemorySecureStore store;
  late FakeCaptureBridge bridge;

  setUp(() {
    db = createTestDatabase();
    store = MemorySecureStore();
    bridge = FakeCaptureBridge();
  });
  tearDown(() => db.close());

  final next = find.byKey(const Key('onboarding-next'));
  final back = find.byKey(const Key('onboarding-back'));

  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(1080, 2400),
    AccountMode? accountMode = AccountMode.local,
  }) async {
    // Pantalla de teléfono, como el resto de pruebas de la app.
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(store: store, accountMode: accountMode),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          captureBridgeProvider.overrideWithValue(bridge),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Finder forward() => next;
  Future<void> advance(WidgetTester tester) => tap(tester, forward());

  /// La bienvenida, lo que hace la app (D110) y los pasos de D95.
  final titles = [
    '¡Bienvenido a Hoymoni!',
    ...OnboardingFeatures.titles,
    'Inicia con tu cuenta de Google',
    'Elige y modifica tu avatar',
    'Tus monedas',
    'Tus cuentas y saldos',
    'Tus preferencias',
    'Mantén tu información siempre segura',
  ];

  testWidgets('los pasos en orden, con Atrás y el gesto de volver', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text(titles.first), findsOneWidget);
    expect(find.text('Comenzar'), findsOneWidget);
    expect(back, findsNothing);
    expect(find.bySemanticsLabel('Paso 1 de ${titles.length}'), findsOneWidget);

    for (var i = 1; i < titles.length; i++) {
      await advance(tester);
      expect(find.text(titles[i]), findsOneWidget, reason: titles[i]);
      expect(
        find.bySemanticsLabel('Paso ${i + 1} de ${titles.length}'),
        findsOneWidget,
      );
    }
    // Último paso: decidir el PIN, sin "Siguiente" ni "Omitir".
    expect(next, findsNothing);
    expect(onboardingSkip, findsNothing);
    expect(find.text('Crear un PIN'), findsOneWidget);
    expect(find.text('Continuar sin PIN'), findsOneWidget);

    // El gesto de volver retrocede un paso (no cierra la app).
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(titles[OnboardingSteps.preferences]), findsOneWidget);
    await tap(tester, back);
    expect(find.text(titles[OnboardingSteps.accounts]), findsOneWidget);
  });

  testWidgets('"Omitir" lleva a la configuración y la omite paso a paso; '
      '"Continuar sin PIN" entra a la app', (tester) async {
    await pumpApp(tester);
    await tap(tester, onboardingSkip);
    for (var i = OnboardingSteps.currency; i < titles.length; i++) {
      expect(find.text(titles[i]), findsOneWidget, reason: titles[i]);
      if (i < titles.length - 1) await tap(tester, onboardingSkip);
    }
    expect(onboardingSkip, findsNothing);
    await tap(tester, find.byKey(const Key('onboarding-no-pin')));

    expect(find.text('Hola'), findsOneWidget);
    expect(find.byType(FloatingNavBar), findsOneWidget);
    expect(store.values.containsKey('pin_hash'), isFalse);
  });

  testWidgets('"Crear un PIN" usa el mismo PIN de Ajustes › Seguridad', (
    tester,
  ) async {
    await pumpApp(tester);
    while (find.byKey(const Key('onboarding-create-pin')).evaluate().isEmpty) {
      await tap(tester, onboardingSkip);
    }
    await tap(tester, find.byKey(const Key('onboarding-create-pin')));
    Future<void> typePin(String pin) async {
      for (final digit in pin.split('')) {
        await tester.tap(find.byKey(Key('pin-key-$digit')));
        await tester.pump();
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }

    await typePin('2580');
    await tap(tester, find.byKey(const Key('pin-continue')));
    expect(find.text('Repite el PIN'), findsOneWidget);
    await typePin('2580');
    for (var i = 0; i < 20 && find.text('Hola').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('Hola'), findsOneWidget);
    expect(store.values['pin_hash'], isNotNull);
    expect(store.values['pin_hash'], isNot(contains('2580')));
  });

  testWidgets('lo que hace la app, en seis pantallas: el avatar con el '
      'teléfono o el trofeo donde tienen que ver (D110)', (tester) async {
    await pumpApp(tester);
    AvatarItem item() => tester
        .widget<Avatar3d>(
          find.descendant(
            of: find.byType(OnboardingHero),
            matching: find.byType(Avatar3d),
          ),
        )
        .item;
    expect(OnboardingFeatures.count, OnboardingSteps.features);
    expect(item(), AvatarItem.none);
    const items = [
      AvatarItem.phone, // registrar sin escribir
      AvatarItem.phone, // pagos (los avisos llegan al teléfono)
      AvatarItem.none,
      AvatarItem.none,
      AvatarItem.phone, // widget y acceso directo
      AvatarItem.trophy, // logros
    ];
    for (var i = 0; i < items.length; i++) {
      await advance(tester);
      final step = OnboardingSteps.firstFeature + i;
      expect(find.text(titles[step]), findsOneWidget, reason: titles[step]);
      expect(item(), items[i], reason: titles[step]);
      expect(onboardingSkip, findsOneWidget);
    }
    // En la de Excel, solo los formatos que se leen (.xls no se promete).
    await tap(tester, back);
    expect(
      find.textContaining(
        TableFile.formats.map((f) => f.toUpperCase()).join(', '),
      ),
      findsOneWidget,
    );
    expect(find.textContaining('XLS,'), findsNothing);
    await advance(tester);
    await advance(tester);
    expect(find.text(titles[OnboardingSteps.account]), findsOneWidget);
    expect(item(), AvatarItem.none);
  });

  testWidgets('en un teléfono pequeño ningún paso se desborda', (tester) async {
    await pumpApp(tester, size: const Size(720, 1280)); // 288 × 512 dp
    for (var i = 1; i < titles.length; i++) {
      expect(tester.takeException(), isNull);
      await advance(tester);
    }
    expect(tester.takeException(), isNull);
    expect(find.text(titles.last), findsOneWidget);
  });

  testWidgets('se avanza y se vuelve deslizando', (tester) async {
    await pumpApp(tester);
    Future<void> swipe(double dx) async {
      // En los textos: arriba, en el paso del avatar, se gira al avatar.
      await tester.flingFrom(const Offset(216, 640), Offset(dx, 0), 1200);
      await tester.pumpAndSettle();
    }

    for (var i = 1; i < titles.length; i++) {
      await swipe(-250);
      expect(find.text(titles[i]), findsOneWidget, reason: titles[i]);
      expect(
        find.bySemanticsLabel('Paso ${i + 1} de ${titles.length}'),
        findsOneWidget,
      );
    }
    expect(find.text('Crear un PIN'), findsOneWidget);
    await swipe(250);
    expect(find.text(titles[OnboardingSteps.preferences]), findsOneWidget);
  });

  testWidgets('deslizando no se salta el paso de la cuenta sin elegir', (
    tester,
  ) async {
    await pumpApp(tester, accountMode: null);
    Future<void> swipe() async {
      await tester.flingFrom(
        const Offset(380, 560),
        const Offset(-250, 0),
        1200,
      );
      await tester.pumpAndSettle();
    }

    for (var i = 0; i < OnboardingSteps.account + 3; i++) {
      await swipe();
    }
    expect(find.text(titles[OnboardingSteps.account]), findsOneWidget);
    expect(next, findsNothing);

    await tap(tester, find.byKey(const Key('privacy-tick')));
    await tap(tester, find.byKey(const Key('welcome-local')));
    expect(find.text(titles[OnboardingSteps.avatar]), findsOneWidget);
    await tap(tester, next);
    expect(find.text(titles[OnboardingSteps.currency]), findsOneWidget);
  });

  testWidgets('con "quitar animaciones" los pasos cambian sin moverse', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await pumpApp(tester, accountMode: null);
    // "Comenzar" se cambia por "Atrás" y "Siguiente" con un fundido corto.
    await tap(tester, next);
    for (var i = 2; i <= OnboardingSteps.account; i++) {
      await tester.tap(forward());
      await tester.pump();
      await tester.pump();
      expect(find.text(titles[i]), findsOneWidget, reason: titles[i]);
    }
    await tap(tester, find.byKey(const Key('privacy-tick')));
    await tap(tester, find.byKey(const Key('welcome-local')));
    expect(find.text(titles[OnboardingSteps.avatar]), findsOneWidget);
    for (var i = OnboardingSteps.currency; i < titles.length; i++) {
      await tester.tap(forward());
      await tester.pump();
      await tester.pump();
      expect(find.text(titles[i]), findsOneWidget, reason: titles[i]);
    }
  });

  testWidgets('el mismo avatar acompaña todo el recorrido', (tester) async {
    await pumpApp(tester);
    final hero = tester.state(find.byType(OnboardingHero));
    OnboardingHero widget() => tester.widget(find.byType(OnboardingHero));
    expect(widget().config, AvatarConfig.defaults);
    for (var i = 1; i < titles.length; i++) {
      await advance(tester);
      expect(tester.state(find.byType(OnboardingHero)), same(hero));
      if (i == OnboardingSteps.avatar) {
        await tap(tester, find.byKey(const Key('avatar-next')));
      }
    }
    expect(widget().config.style, AvatarStyle.femaleStraight);
  });

  test('el texto blanco se lee sobre todos los fondos (4,5:1)', () {
    for (final (_, bottom) in OnboardingPalette.pages) {
      expect(
        LookStyle.contrast(OnboardingPalette.on, bottom),
        greaterThanOrEqualTo(4.5),
        reason: '$bottom',
      );
    }
    expect(OnboardingPalette.pages, hasLength(titles.length));
    expect(HeroSpot.all, hasLength(titles.length));
    expect(OnboardingPalette.at(3), OnboardingPalette.pages[3]);
  });

  testWidgets('las 4 pestañas navegan', (tester) async {
    await pumpApp(tester);
    await skipOnboarding(tester);

    await tester.tap(find.text('Movimientos'));
    await tester.pumpAndSettle();
    expect(find.text('Sin movimientos'), findsOneWidget);

    await tester.tap(find.text('Datos'));
    await tester.pumpAndSettle();
    expect(find.text('Tabla vacía'), findsOneWidget);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsOneWidget);
  });
}

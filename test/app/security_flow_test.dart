import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/features/security/presentation/brand_intro.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/achievements.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

/// Reloj que la prueba puede adelantar.
final class TestClock implements Clock {
  TestClock(this.current);

  DateTime current;

  @override
  DateTime now() => current;
}

void main() {
  late AppDatabase db;
  late MemorySecureStore store;
  late TestClock clock;
  late FakeBiometricAuth biometrics;
  late FakeWindowPrivacy privacy;

  setUp(() {
    db = createTestDatabase();
    store = MemorySecureStore();
    clock = TestClock(DateTime(2026, 11, 30, 10));
    biometrics = FakeBiometricAuth();
    privacy = FakeWindowPrivacy();
  });
  tearDown(() => db.close());

  /// Deja terminar el cálculo de la huella del PIN (asíncrono real).
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump();
  }

  Future<void> startApp(WidgetTester tester) async {
    // Tamaño de un teléfono (el teclado del PIN no cabe en 800×600).
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(
            store: store,
            biometrics: biometrics,
            privacy: privacy,
          ),
          clockProvider.overrideWithValue(clock),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pump();
    await settle(tester);
  }

  Future<void> pumpApp(WidgetTester tester) async {
    await startApp(tester);
    // Deja terminar la animación de entrada.
    await tester.pumpAndSettle();
  }

  Future<void> typePin(WidgetTester tester, String pin) async {
    for (final digit in pin.split('')) {
      await tester.tap(find.byKey(Key('pin-key-$digit')));
      await tester.pump();
    }
    await settle(tester);
  }

  Future<void> presetPin(WidgetTester tester, {bool withBiometrics = false}) =>
      tester.runAsync(() async {
        final repo = SecurityRepository(store, testPinHasher);
        await repo.setPin('2580');
        if (withBiometrics) await repo.setBiometrics(enabled: true);
      });

  Future<void> leaveAndReturn(WidgetTester tester) async {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
  }

  final lockScreen = find.byKey(const Key('lock-screen'));

  testWidgets('sin PIN, al abrir se ve la animación de entrada y luego la '
      'app; volver a la app no la repite', (tester) async {
    await startApp(tester);
    expect(find.byType(BrandIntro), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(BrandIntro), findsNothing);
    expect(onboardingSkip, findsOneWidget);

    await leaveAndReturn(tester);
    expect(find.byType(BrandIntro), findsNothing);
  });

  testWidgets('activar el PIN en Ajustes y pedirlo al volver a la app', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(lockScreen, findsNothing);
    await skipOnboarding(tester);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Seguridad'), 200);
    // Arriba de la lista: no queda detrás de la barra de navegación.
    await tester.ensureVisible(find.text('Seguridad'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seguridad'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('security-pin')));
    await tester.pumpAndSettle();
    // Un PIN obvio se rechaza.
    await typePin(tester, '1234');
    await tester.tap(find.byKey(const Key('pin-continue')));
    await settle(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('pin-error'))).data,
      'No uses números consecutivos.',
    );
    await typePin(tester, '2580');
    await tester.tap(find.byKey(const Key('pin-continue')));
    await settle(tester);
    expect(find.text('Repite el PIN'), findsOneWidget);
    await typePin(tester, '2580');
    await tester.pumpAndSettle();
    await settle(tester);

    expect(store.values['pin_hash'], isNotNull);
    expect(store.values.values.any((v) => v.contains('2580')), isFalse);
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const Key('security-pin')))
          .value,
      isTrue,
    );

    // Volver de una pantalla del sistema abierta por la app no bloquea.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).last),
    );
    await container.read(externalActivityProvider).run(() async {
      await leaveAndReturn(tester);
    });
    expect(lockScreen, findsNothing);

    // Salir de verdad sí (ajuste "Inmediatamente").
    clock.current = clock.current.add(const Duration(minutes: 1));
    await leaveAndReturn(tester);
    expect(lockScreen, findsOneWidget);

    await typePin(tester, '1111');
    expect(
      tester.widget<Text>(find.byKey(const Key('lock-message'))).data,
      'PIN incorrecto.',
    );
    await typePin(tester, '2580');
    await tester.pumpAndSettle();
    expect(lockScreen, findsNothing);
    // Sigue en la misma pantalla: nada se perdió.
    expect(find.text('Bloquear con PIN'), findsOneWidget);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.locked), 1);
  });

  testWidgets('al abrir pide el PIN; tras 5 fallos hay que esperar', (
    tester,
  ) async {
    await presetPin(tester);
    await pumpApp(tester);
    expect(lockScreen, findsOneWidget);
    expect(onboardingSkip, findsNothing);

    for (var i = 0; i < 4; i++) {
      await typePin(tester, '1111');
    }
    expect(
      tester.widget<Text>(find.byKey(const Key('lock-message'))).data,
      contains('Después de 1 intento más'),
    );
    await typePin(tester, '1111');
    expect(
      tester.widget<Text>(find.byKey(const Key('lock-message'))).data,
      'Demasiados intentos. Intenta de nuevo en 30 s.',
    );
    expect(store.values['lock_failures'], '5');

    // Mientras espera, ni el PIN correcto entra.
    await typePin(tester, '2580');
    expect(lockScreen, findsOneWidget);

    clock.current = clock.current.add(const Duration(seconds: 31));
    await tester.pump(const Duration(seconds: 1));
    await typePin(tester, '2580');
    // Tras el PIN correcto, la app directo: la animación de entrada solo se
    // ve al abrir.
    await tester.pump();
    expect(find.byType(BrandIntro), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(BrandIntro), findsNothing);
    expect(lockScreen, findsNothing);
    expect(onboardingSkip, findsOneWidget);
    expect(store.values['lock_failures'], '0');
  });

  testWidgets('con huella activada, desbloquea al abrir', (tester) async {
    biometrics.available = true;
    await presetPin(tester, withBiometrics: true);
    await pumpApp(tester);
    await settle(tester);
    await tester.pumpAndSettle();
    expect(biometrics.prompts, 1);
    expect(lockScreen, findsNothing);
    expect(onboardingSkip, findsOneWidget);
  });

  testWidgets('la huella espera a que termine la animación de entrada', (
    tester,
  ) async {
    biometrics
      ..available = true
      ..result = false;
    await presetPin(tester, withBiometrics: true);
    await startApp(tester);
    expect(find.byType(BrandIntro), findsOneWidget);
    expect(lockScreen, findsNothing);
    expect(biometrics.prompts, 0);

    await tester.pumpAndSettle();
    expect(find.byType(BrandIntro), findsNothing);
    expect(lockScreen, findsOneWidget);
    expect(biometrics.prompts, 1);
  });

  testWidgets('si la huella falla, queda el PIN', (tester) async {
    biometrics
      ..available = true
      ..result = false;
    await presetPin(tester, withBiometrics: true);
    await pumpApp(tester);
    await settle(tester);
    expect(lockScreen, findsOneWidget);
    expect(find.byKey(const Key('lock-biometrics')), findsOneWidget);
    await typePin(tester, '2580');
    await tester.pumpAndSettle();
    expect(lockScreen, findsNothing);
  });

  testWidgets('ocultar el contenido en apps recientes', (tester) async {
    await pumpApp(tester);
    await skipOnboarding(tester);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Seguridad'), 200);
    // Arriba de la lista: no queda detrás de la barra de navegación.
    await tester.ensureVisible(find.text('Seguridad'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seguridad'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('security-hide')));
    await settle(tester);
    await tester.pumpAndSettle();
    expect(privacy.hidden, isTrue);
    expect(store.values['hide_content'], 'true');
    // Sin PIN, ocultar no bloquea la app.
    await leaveAndReturn(tester);
    expect(lockScreen, findsNothing);
  });
}

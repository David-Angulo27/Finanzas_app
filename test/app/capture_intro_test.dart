import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/theme/capture_colors.dart';
import 'package:finanzas_app/app/theme/look_palette.dart';
import 'package:finanzas_app/app/theme/onboarding_palette.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/capture_bridge.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/features/capture/presentation/capture_intro.dart';
import 'package:finanzas_app/features/capture/presentation/detected_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

const title = 'Tus gastos se registran solos, tú decides';

void main() {
  late AppDatabase db;
  late FakeCaptureBridge bridge;

  setUp(() {
    db = createTestDatabase();
    bridge = FakeCaptureBridge();
  });
  tearDown(() => db.close());

  final activate = find.byKey(const Key('capture-intro-activate'));
  final later = find.byKey(const Key('capture-intro-later'));
  final news = find.byType(CaptureNewsPage);
  final accept = find.text('Aceptar y continuar');

  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(1080, 2400),
    MemorySecureStore? store,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(store: store),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          captureBridgeProvider.overrideWithValue(bridge),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
  }

  /// Quien ya usaba la app: terminó el recorrido antes de que existiera.
  Future<void> oldUser(WidgetTester tester) => tester.runAsync(() async {
    await DriftProfileRepository(db).completeOnboarding(displayName: 'Ana');
    await db.customUpdate(
      'UPDATE capture_preferences SET intro_seen_at = NULL',
      updates: {db.capturePreferencesTable},
    );
  });

  Future<({bool enabled, bool seen})> saved(WidgetTester tester) async {
    final prefs = (await tester.runAsync(
      () => DriftCaptureSettingsRepository(db).watchPreferences().first,
    ))!;
    return (enabled: prefs.isEnabled, seen: prefs.introSeenAt != null);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await settleBackgroundTasks(tester);
  }

  group('En el recorrido (paso de preferencias, D95)', () {
    final setupOn = find.byKey(const Key('setup-capture-on'));

    Future<void> openStep(WidgetTester tester) async {
      await pumpApp(tester);
      for (var i = 0; i < CaptureIntroStep.step; i++) {
        await tester.tap(find.byKey(const Key('onboarding-next')));
        await tester.pumpAndSettle();
      }
      expect(find.text('Tus preferencias'), findsOneWidget);
      expect(find.text('Gastos automáticos por SMS'), findsOneWidget);
    }

    testWidgets('sin activarla, sigue sin encender nada', (tester) async {
      await openStep(tester);
      await tap(tester, find.byKey(const Key('onboarding-next')));
      expect(find.text('Mantén tu información siempre segura'), findsOneWidget);
      expect((await saved(tester)).enabled, isFalse);
      expect(bridge.opened, 0);

      // Y ya no sale como novedad.
      await skipOnboarding(tester);
      await settleBackgroundTasks(tester);
      expect(find.text('Hola'), findsOneWidget);
      expect(news, findsNothing);
      expect((await saved(tester)).seen, isTrue);
    });

    testWidgets('"Activar" explica el permiso y la deja encendida', (
      tester,
    ) async {
      await openStep(tester);
      await tester.ensureVisible(setupOn);
      await tap(tester, setupOn);
      expect(find.text('Qué descarta'), findsOneWidget);
      expect(bridge.smsAsked, 0);
      await tap(tester, accept);
      expect(bridge.smsAsked, 1);
      expect(bridge.opened, 0);
      await tap(tester, accept);
      expect(bridge.opened, 1);
      expect((await saved(tester)).enabled, isTrue);
      expect(bridge.wallet, isNotEmpty);
      // Ya no hay nada que activar, y sigue en el mismo paso.
      expect(setupOn, findsNothing);
      expect(find.text('Activada'), findsOneWidget);
      expect(find.text('Tus preferencias'), findsOneWidget);
    });

    testWidgets('en iOS no promete leer los mensajes', (tester) async {
      bridge = FakeCaptureBridge(isSupported: false);
      await pumpApp(tester);
      for (var i = 0; i < CaptureIntroStep.step; i++) {
        await tester.tap(find.byKey(const Key('onboarding-next')));
        await tester.pumpAndSettle();
      }
      expect(find.text('Solo en Android'), findsOneWidget);
      expect(setupOn, findsNothing);
    });
  });

  group('Como novedad', () {
    testWidgets('sale una sola vez a quien ya usaba la app', (tester) async {
      await oldUser(tester);
      await pumpApp(tester);
      expect(news, findsOneWidget);
      expect(find.text(title), findsOneWidget);
      expect(find.text('Nuevo'), findsOneWidget);
      expect((await saved(tester)).seen, isTrue);

      await tap(tester, later);
      expect(news, findsNothing);
      expect((await saved(tester)).enabled, isFalse);

      // Al abrirla de nuevo, ya no.
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester);
      expect(news, findsNothing);
    });

    testWidgets('"Activar ahora" la enciende y vuelve al inicio', (
      tester,
    ) async {
      await oldUser(tester);
      await pumpApp(tester);
      await tap(tester, activate);
      await tap(tester, accept);
      await tap(tester, accept);
      expect(news, findsNothing);
      expect(find.text('Hola, Ana'), findsOneWidget);
      expect((await saved(tester)).enabled, isTrue);
      expect(bridge.wallet, isNotEmpty);
    });

    testWidgets('sin dar el permiso también se puede salir', (tester) async {
      bridge
        ..grants = false
        ..smsAnswer = PhoneAnswer.denied;
      await oldUser(tester);
      await pumpApp(tester);
      await tap(tester, activate);
      await tap(tester, accept);
      await tap(tester, accept);
      expect(find.text('Hola, Ana'), findsOneWidget);
      // No queda encendida sin poder leer nada, y se ofrece ayuda.
      expect((await saved(tester)).enabled, isFalse);
      await tap(tester, find.text('Ayuda'));
      expect(find.textContaining('Ajuste restringido'), findsOneWidget);
      await tap(tester, find.text('Ahora no'));
    });

    testWidgets('si ya la tenía encendida, no ofrece activarla', (
      tester,
    ) async {
      bridge
        ..allowed = true
        ..smsAllowed = true;
      await oldUser(tester);
      await tester.runAsync(() => turnOnCapture(db));
      await pumpApp(tester);
      expect(news, findsOneWidget);
      expect(activate, findsNothing);
      await tap(tester, find.text('Entendido'));
      expect(news, findsNothing);
    });

    /// Quien ya la tenía encendida antes de la versión 14 de la base.
    Future<void> readByNotifications(WidgetTester tester) =>
        tester.runAsync(() async {
          await DriftProfileRepository(db)
              .completeOnboarding(displayName: 'Ana');
          await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
          await db.customUpdate(
            'UPDATE capture_preferences SET sms_invite_pending = 1',
            updates: {db.capturePreferencesTable},
          );
        });

    testWidgets('a quien ya la usaba lo invita una vez a activar los SMS', (
      tester,
    ) async {
      bridge.allowed = true;
      await readByNotifications(tester);
      await pumpApp(tester);
      expect(news, findsOneWidget);
      expect(find.text('Activa los SMS de tu banco'), findsOneWidget);
      await tap(tester, activate);
      await tap(tester, accept);
      expect(bridge.smsAsked, 1);
      expect(bridge.sms, isTrue);
      // Google Wallet sigue como estaba.
      expect(bridge.wallet, isNotEmpty);
      expect(bridge.opened, 0);
    });

    testWidgets('si dice que más tarde, no se insiste', (tester) async {
      bridge.allowed = true;
      await readByNotifications(tester);
      await pumpApp(tester);
      await tap(tester, later);
      await tester.pumpWidget(const SizedBox());
      await pumpApp(tester);
      expect(news, findsNothing);
      expect((bridge.smsAsked, bridge.sms), (0, false));
      expect((await saved(tester)).enabled, isTrue);
    });

    testWidgets('si la app se abrió por un aviso, espera a la próxima', (
      tester,
    ) async {
      bridge.openedNotice = '';
      await oldUser(tester);
      await pumpApp(tester);
      expect(find.byType(DetectedPage), findsOneWidget);
      expect(news, findsNothing);
      expect((await saved(tester)).seen, isFalse);
    });

    testWidgets('con la app bloqueada, espera a que se abra', (tester) async {
      final store = MemorySecureStore();
      await tester.runAsync(
        () => SecurityRepository(store, testPinHasher).setPin('2580'),
      );
      await oldUser(tester);
      await pumpApp(tester, store: store);
      expect(find.byKey(const Key('lock-screen')), findsOneWidget);
      expect((await saved(tester)).seen, isFalse);
      for (final digit in '2580'.split('')) {
        await tester.tap(find.byKey(Key('pin-key-$digit')));
        await tester.pump();
      }
      await settleBackgroundTasks(tester);
      expect(news, findsOneWidget);
    });

    testWidgets('en un teléfono pequeño y con letra grande no se desborda', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await oldUser(tester);
      await pumpApp(tester, size: const Size(720, 1280)); // 288 × 512 dp
      expect(news, findsOneWidget);
      expect(tester.takeException(), isNull);
      expect(activate.hitTestable(), findsOneWidget);
      expect(later.hitTestable(), findsOneWidget);
    });
  });

  test('"Activar ahora" se distingue del fondo y se lee', () {
    const colors = CaptureColors.dark;
    final (_, background) = OnboardingPalette.pages[CaptureIntroStep.step];
    expect(
      LookStyle.contrast(colors.accent, background),
      greaterThanOrEqualTo(3),
    );
    expect(
      LookStyle.contrast(colors.onAccent, colors.accent),
      greaterThanOrEqualTo(4.5),
    );
  });
}

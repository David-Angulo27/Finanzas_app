import 'package:drift/drift.dart' show Variable;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_detected_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/features/capture/presentation/inbox_cleared_avatar.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_3d.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_motion.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Los dos momentos del avatar (D81): se asoma en Inicio cuando hay algo por
/// revisar y celebra al vaciar la bandeja.
void main() {
  late AppDatabase db;
  late DriftDetectedRepository detected;
  final now = DateTime(2026, 12, 9, 20, 16);

  setUp(() async {
    db = createTestDatabase();
    detected = DriftDetectedRepository(db, DriftLedgerRepository(db));
    await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Ahorros',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: Money.major(1000000, 'COP'),
        openingDate: LocalDate(2026, 1, 1),
        lastDigits: '5678',
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> detect(String merchant, int amount) => detected.add(
    ExtractedTransaction(
      source: CaptureSource.sms,
      type: DetectedType.expense,
      amount: Money.major(amount, 'COP'),
      merchant: merchant,
      merchantKey: merchant.toLowerCase(),
      last4: '5678',
      occurredAt: now,
      receivedAt: now,
      confidence: CaptureConfidence.high,
      layer: ExtractionLayer.template,
      fingerprint: merchant,
    ),
  );

  Future<void> pumpHome(
    WidgetTester tester, {
    bool still = false,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(900, 2000);
    tester.view.devicePixelRatio = 2.5;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    if (still) {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
    }
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          clockProvider.overrideWithValue(FixedClock(now)),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
  }

  /// Veces que ya salió la presentación de la bandeja (D97).
  Future<void> setIntroShows(int shows) => db.customUpdate(
    'UPDATE capture_preferences SET home_intro_shows = ?',
    variables: [Variable.withInt(shows)],
    updates: {db.capturePreferencesTable},
  );
  Future<int> introShows(WidgetTester tester) async => (await tester.runAsync(
    () => db
        .customSelect('SELECT home_intro_shows AS n FROM capture_preferences')
        .getSingle(),
  ))!.read<int>('n');

  final peek = find.byKey(const Key('home-avatar-peek'));
  final bubble = find.byKey(const Key('home-detected-bubble'));

  /// Si hace una animación distinta de estar de pie: saluda o celebra.
  bool moving(WidgetTester tester, Finder parent) {
    final pose = tester
        .widget<Avatar3d>(
          find.descendant(of: parent, matching: find.byType(Avatar3d)),
        )
        .pose;
    return pose.clip != AvatarClip.idle;
  }

  /// Deja pasar [seconds] y dice si en algún cuadro se movió.
  Future<bool> sawMove(
    WidgetTester tester,
    Finder parent, {
    int seconds = 4,
  }) async {
    var moved = false;
    for (var i = 0; i < seconds * 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      if (parent.evaluate().isNotEmpty) moved |= moving(tester, parent);
    }
    return moved;
  }

  testWidgets('sin nada por revisar, el inicio es el de siempre', (
    tester,
  ) async {
    // Ya presentó la bandeja sus 3 veces (D97).
    await setIntroShows(3);
    await pumpHome(tester);
    expect(find.text('Hola'), findsOneWidget);
    expect(peek, findsNothing);
    expect(bubble, findsNothing);
  });

  group('presentación de "Movimientos detectados" (D97)', () {
    final close = find.byKey(const Key('home-intro-close'));

    testWidgets('las primeras veces saluda y la presenta, y cuenta una vez', (
      tester,
    ) async {
      await pumpHome(tester);
      // El saludo ya pasó mientras abría (es el mismo de D81).
      expect(peek, findsOneWidget);
      expect(
        find.descendant(
          of: bubble,
          matching: find.textContaining('Movimientos detectados'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: bubble, matching: find.textContaining(r'$')),
        findsNothing,
      );
      expect(await introShows(tester), 1);

      // Ir a otra pestaña y volver no la cuenta otra vez ni repite el saludo.
      await tester.tap(find.text('Informes').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Inicio').last);
      expect(await sawMove(tester, peek), isFalse);
      expect(peek, findsOneWidget);
      expect(await introShows(tester), 1);
    });

    testWidgets('al cerrarla se va y no vuelve a salir', (tester) async {
      await pumpHome(tester);
      await tester.pumpAndSettle();
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(peek, findsNothing);
      expect(await introShows(tester), 3);
      await settleBackgroundTasks(tester);
    });

    testWidgets('el globo abre la bandeja', (tester) async {
      await pumpHome(tester);
      await tester.pumpAndSettle();
      await tester.tap(bubble);
      await tester.pumpAndSettle();
      expect(find.text('Movimientos detectados'), findsWidgets);
      expect(await introShows(tester), 3);
      await settleBackgroundTasks(tester);
    });

    testWidgets('la tercera vez sale hasta cerrarla, y no pasa de 3', (
      tester,
    ) async {
      await setIntroShows(2);
      await pumpHome(tester);
      await tester.pumpAndSettle();
      expect(await introShows(tester), 3);
      // Con eso completó las 3, pero no se va sola.
      expect(peek, findsOneWidget);
    });

    testWidgets('si llegan movimientos, el globo los cuenta', (tester) async {
      await pumpHome(tester);
      await tester.pumpAndSettle();
      await tester.runAsync(() => detect('RAPPI', 45900));
      await tester.pumpAndSettle();
      expect(find.text('Tienes 1 movimiento por revisar'), findsOneWidget);
      expect(close, findsNothing);
      await settleBackgroundTasks(tester);
    });
  });

  testWidgets('saluda una vez por cada detección nueva, sin importes', (
    tester,
  ) async {
    await setIntroShows(3);
    await pumpHome(tester);
    await tester.runAsync(() => detect('RAPPI', 45900));
    expect(await sawMove(tester, peek), isTrue);
    expect(find.text('Tienes 1 movimiento por revisar'), findsOneWidget);
    expect(
      find.descendant(of: bubble, matching: find.textContaining(r'$')),
      findsNothing,
    );
    // Ya saludó: se queda quieto.
    expect(moving(tester, peek), isFalse);

    // Ir a otra pestaña y volver no lo repite.
    await tester.tap(find.text('Informes').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Inicio').last);
    expect(await sawMove(tester, peek), isFalse);
    expect(peek, findsOneWidget);

    // Llega otro: vuelve a saludar.
    await tester.runAsync(() => detect('NETFLIX', 30000));
    expect(await sawMove(tester, peek), isTrue);
    expect(find.text('Tienes 2 movimientos por revisar'), findsOneWidget);
    await settleBackgroundTasks(tester);
  });

  testWidgets('el globo abre la bandeja; al vaciarla celebra y en Inicio se '
      'esconde', (tester) async {
    await tester.runAsync(() => detect('RAPPI', 45900));
    await pumpHome(tester);
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(find.text('Por revisar'), findsOneWidget);
    expect(find.byType(InboxClearedAvatar), findsNothing);

    await tester.tap(find.byTooltip('Descartar'));
    expect(await sawMove(tester, find.byType(InboxClearedAvatar)), isTrue);
    expect(find.text('Nada por revisar'), findsOneWidget);
    expect(moving(tester, find.byType(InboxClearedAvatar)), isFalse);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(peek, findsNothing);
    expect(bubble, findsNothing);

    // Al volver a entrar con la bandeja vacía, ya no está.
    await tester.tap(find.byKey(const Key('capture-inbox')));
    await tester.pumpAndSettle();
    expect(find.text('Nada por revisar'), findsOneWidget);
    expect(find.byType(InboxClearedAvatar), findsNothing);
    await settleBackgroundTasks(tester);
  });

  testWidgets('borrar todo de una vez no se celebra', (tester) async {
    await tester.runAsync(() => detect('RAPPI', 45900));
    await pumpHome(tester);
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar lo no confirmado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar'));
    await tester.pumpAndSettle();
    expect(find.text('Nada por revisar'), findsOneWidget);
    expect(find.byType(InboxClearedAvatar), findsNothing);
    await settleBackgroundTasks(tester);
  });

  testWidgets('con las animaciones quitadas aparece quieto', (tester) async {
    await pumpHome(tester, still: true);
    await tester.runAsync(() => detect('RAPPI', 45900));
    expect(await sawMove(tester, peek), isFalse);
    expect(bubble, findsOneWidget);

    await tester.tap(bubble);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Descartar'));
    expect(await sawMove(tester, find.byType(InboxClearedAvatar)), isFalse);
    expect(find.byType(InboxClearedAvatar), findsOneWidget);
    await settleBackgroundTasks(tester);
  });

  testWidgets('con la letra al doble cabe, y el globo se puede tocar', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await tester.runAsync(() => detect('RAPPI', 45900));
    await pumpHome(tester, textScale: 2);
    expect(bubble, findsOneWidget);
    expect(tester.getSize(bubble).height, greaterThanOrEqualTo(48));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });

  test('cada gesto empieza y termina de pie', () {
    for (final move in AvatarMove.values) {
      for (final t in [0.0, 1.0]) {
        final pose = move.at(t);
        expect(pose.clip, AvatarClip.idle, reason: '$move en $t');
        expect(
          [
            pose.time,
            pose.lift,
            pose.squash,
            pose.headPitch,
            pose.headRoll,
            pose.rightArm,
          ],
          everyElement(0),
          reason: '$move en $t',
        );
      }
    }
  });
}

import 'package:drift/drift.dart' show Variable;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/capture_bridge.dart';
import 'package:finanzas_app/data/repositories/drift_budget_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/features/achievements/achievement_providers.dart';
import 'package:finanzas_app/features/achievements/presentation/achievements_page.dart';
import 'package:finanzas_app/features/permissions/permission_texts.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_3d.dart';
import 'package:finanzas_app/features/recurring/presentation/recurring_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/achievements.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_permissions.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Los logros de Descubre Hoymoni (D111): la tarjeta del trofeo en Inicio,
/// los dos grupos de Logros con "Probar", y lo ya hecho antes de esta versión
/// sin celebrar. Que cada uno se gane al hacer la acción se prueba en la
/// prueba de cada función (escanear, compartir, calendario…).
void main() {
  late AppDatabase db;
  late FakePhonePermissions phone;
  final now = DateTime(2026, 12, 24, 10);

  setUp(() {
    db = createTestDatabase();
    // Sin cámara: "Probar" de Sin teclear se queda en su explicación.
    phone = FakePhonePermissions()
      ..camera = false
      ..cameraAnswer = PhoneAnswer.denied;
  });
  tearDown(() => db.close());

  Future<ProviderContainer> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(phone: phone),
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
    return ProviderScope.containerOf(tester.element(find.byType(FinanzasApp)));
  }

  final card = find.byKey(const Key('achievements-home-card'));

  Future<void> showCard(WidgetTester tester) async {
    await tester.scrollUntilVisible(
      card,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('en Inicio, el trofeo en 3D cuenta los logros y "Probar" abre '
      'el lector de facturas', (tester) async {
    await pumpHome(tester);
    await showCard(tester);
    expect(
      find.descendant(of: card, matching: find.text('0 de 20')),
      findsOneWidget,
    );
    final trophy = tester.widget<Avatar3d>(
      find.descendant(of: card, matching: find.byType(Avatar3d)),
    );
    expect(trophy.alone, isTrue);
    expect(trophy.item, AvatarItem.trophy);
    expect(trophy.framing, AvatarFraming.item);
    // Lo primero por descubrir, con su pista.
    expect(find.byKey(const Key('achievements-home-next')), findsOneWidget);
    expect(find.text('Sin teclear'), findsOneWidget);
    expect(
      find.text('En un gasto nuevo, toca el ícono del QR.'),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('achievements-home-try')));
    await tester.pumpAndSettle();
    // Abre el gasto y de una vez el lector, que explica la cámara primero.
    expect(find.byKey(const Key('amount')), findsOneWidget);
    expect(find.text(PermissionTexts.cameraForScan.title), findsOneWidget);
  });

  testWidgets('tocar la tarjeta abre Logros en dos grupos, y "Probar" lleva a '
      'la función', (tester) async {
    await pumpHome(tester);
    await showCard(tester);
    await tester.tap(find.text('Logros').first);
    await tester.pumpAndSettle();
    expect(find.byType(AchievementsPage), findsOneWidget);
    expect(find.text('0 de 20'), findsOneWidget);
    expect(find.text('Hábitos'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('achievements-group-habits')))
          .data,
      '0 de 8',
    );
    final page = find
        .descendant(
          of: find.byType(AchievementsPage),
          matching: find.byType(Scrollable),
        )
        .first;
    final discover = find.byKey(const Key('achievements-group-discover'));
    await tester.scrollUntilVisible(discover, 200, scrollable: page);
    await tester.pumpAndSettle();
    expect(find.text('Descubre Hoymoni'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('achievements-group-discover')))
          .data,
      '0 de 12',
    );
    // Los de hábitos no tienen "Probar".
    expect(find.byKey(const Key('achievement-try-firstStep')), findsNothing);
    final tryAutopilot = find.byKey(const Key('achievement-try-autopilot'));
    await tester.scrollUntilVisible(tryAutopilot, 200, scrollable: page);
    await tester.pumpAndSettle();

    await tester.tap(tryAutopilot);
    await tester.pumpAndSettle();
    expect(find.byType(RecurringPage), findsOneWidget);
  });

  testWidgets('al ganar uno, el avatar lo celebra y la tarjeta pasa al '
      'siguiente', (tester) async {
    final container = await pumpHome(tester);
    Future<void> unlock() => tester.runAsync(() async {
      container.read(unlockAchievementProvider)(Achievement.scanned);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await unlock();
    expect(await earnedCount(tester, db, Achievement.scanned), 1);
    expect(find.text('¡Ganaste un logro! 📸 Sin teclear'), findsOneWidget);
    await showCard(tester);
    expect(
      find.descendant(of: card, matching: find.text('1 de 20')),
      findsOneWidget,
    );
    expect(find.text('Te avisé'), findsOneWidget);
    // Ganarlo otra vez no cambia nada.
    await unlock();
    expect(await earnedCount(tester, db, Achievement.scanned), 1);
  });

  testWidgets('lo ya hecho antes de esta versión queda ganado sin celebrar', (
    tester,
  ) async {
    // Lo guardado con D109: solo los 8 de hábitos. Y ya tenía un
    // presupuesto.
    await tester.runAsync(() async {
      final food = (await DriftCategoryRepository(
        db,
      ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
      await DriftBudgetRepository(db).create(
        BudgetInput(categoryId: food, limit: Money.major(500000, 'COP')),
      );
      for (final a in Achievement.of(AchievementGroup.habits)) {
        await db.customStatement(
          'INSERT INTO achievements (key, count, celebrated) VALUES (?, 0, 0)',
          [a.name],
        );
      }
    });
    await pumpHome(tester);
    expect(await earnedCount(tester, db, Achievement.withPlan), 1);
    final row = await tester.runAsync(
      () => db
          .customSelect(
            'SELECT celebrated, earned_at FROM achievements WHERE key = ?',
            variables: [Variable.withString(Achievement.withPlan.name)],
          )
          .getSingle(),
    );
    expect(row!.read<int>('celebrated'), 1);
    expect(row.read<DateTime?>('earned_at'), isNull);
    expect(find.byKey(const Key('home-achievement-bubble')), findsNothing);
  });
}

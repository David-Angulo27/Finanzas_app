import 'package:drift/drift.dart' show Variable;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/achievements/presentation/achievements_page.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_3d.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Los logros (D109): se reconocen en silencio los que ya tenía, el avatar
/// celebra una sola vez con el trofeo lo que gana después, y se puede apagar.
void main() {
  late AppDatabase db;
  late DriftLedgerRepository ledger;
  late String bank;
  late String food;
  final now = DateTime(2026, 12, 24, 10);
  final today = LocalDate(2026, 12, 24);

  setUp(() async {
    db = createTestDatabase();
    ledger = DriftLedgerRepository(db);
    bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Ahorros',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: Money.major(1000000, 'COP'),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
  });
  tearDown(() => db.close());

  Future<void> spend(int amount) => ledger.record(
    ExpenseDraft(
      date: today,
      amount: Money.major(amount, 'COP'),
      accountId: bank,
      categoryId: food,
    ),
  );

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(900, 2000);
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
          clockProvider.overrideWithValue(FixedClock(now)),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
  }

  final celebration = find.byKey(const Key('home-achievement-bubble'));

  Future<int> stored(WidgetTester tester, String key) async =>
      (await tester.runAsync(
        () => db
            .customSelect(
              'SELECT count FROM achievements WHERE key = ?',
              variables: [Variable.withString(key)],
            )
            .getSingleOrNull(),
      ))?.read<int>('count') ??
      -1;

  testWidgets('lo que ya tenía se reconoce sin celebrar', (tester) async {
    await tester.runAsync(() => spend(20000));
    await pumpHome(tester);
    expect(await stored(tester, 'firstStep'), 1);
    expect(celebration, findsNothing);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('1 de 20'), findsOneWidget);
  });

  testWidgets(
    'al ganar un logro, el avatar lo celebra una vez con el trofeo y lleva a '
    'Logros',
    (tester) async {
      await pumpHome(tester);
      expect(await stored(tester, 'firstStep'), 0);
      expect(celebration, findsNothing);

      await tester.runAsync(() => spend(15000));
      await settleBackgroundTasks(tester);
      expect(await stored(tester, 'firstStep'), 1);
      expect(celebration, findsOneWidget);
      expect(find.text('¡Ganaste un logro! 🌱 Primer paso'), findsOneWidget);
      final avatar = tester.widget<Avatar3d>(
        find.descendant(
          of: find.byKey(const Key('home-avatar-peek')),
          matching: find.byType(Avatar3d),
        ),
      );
      expect(avatar.item, AvatarItem.trophy);
      // Ningún importe en el globo.
      expect(
        find.descendant(of: celebration, matching: find.textContaining(r'$')),
        findsNothing,
      );

      await tester.tap(celebration);
      await tester.pumpAndSettle();
      expect(find.byType(AchievementsPage), findsOneWidget);
      expect(find.byKey(const Key('achievements-earned')), findsOneWidget);
      expect(find.text('1 de 20'), findsOneWidget);

      // Ya se celebró: al volver a Inicio no sale otra vez.
      await tester.tap(find.byType(BackButton));
      await settleBackgroundTasks(tester);
      expect(celebration, findsNothing);
    },
  );

  testWidgets('con las celebraciones apagadas, se gana pero no sale', (
    tester,
  ) async {
    await tester.runAsync(
      () => DriftProfileRepository(db).setCelebrateAchievements(enabled: false),
    );
    await pumpHome(tester);
    await tester.runAsync(() => spend(15000));
    await settleBackgroundTasks(tester);
    expect(await stored(tester, 'firstStep'), 1);
    expect(celebration, findsNothing);
  });

  testWidgets('el interruptor de Logros apaga las celebraciones', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-achievements')));
    await tester.pumpAndSettle();
    expect(find.text('0 de 20'), findsOneWidget);
    for (final title in [
      'Primer paso',
      'Datos a salvo',
      'Mes completo',
      'Todo al día',
    ]) {
      expect(find.text(title), findsOneWidget);
    }
    final toggle = find.byKey(const Key('achievements-celebrate'));
    await tester.scrollUntilVisible(
      toggle,
      200,
      scrollable: find
          .descendant(
            of: find.byType(AchievementsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await settleBackgroundTasks(tester);
    final profile = await tester.runAsync(
      () => DriftProfileRepository(db).get(),
    );
    expect(profile!.celebrateAchievements, isFalse);
  });
}

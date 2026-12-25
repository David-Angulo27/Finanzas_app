import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/widget_bridge.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/today_widget/today_widget_content.dart';
import 'package:finanzas_app/features/today_widget/today_widget_sync.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/achievements.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

final class FakeWidgetBridge implements WidgetBridge {
  Map<String, Object?>? content;
  String? key;

  @override
  bool get isSupported => true;

  @override
  Future<void> save(String content) async =>
      this.content = jsonDecode(content) as Map<String, Object?>;

  @override
  Future<String?> avatarKey() async => key;

  /// Si hay un widget puesto en la pantalla de inicio.
  bool pinned = false;

  @override
  Future<bool> hasWidget() async => pinned;

  @override
  Future<void> saveAvatar(String key, WidgetAvatar avatar) async {
    for (final png in [
      avatar.standing,
      avatar.waving,
      avatar.peek,
      avatar.peekWaving,
    ]) {
      expect(png.take(4), [0x89, 0x50, 0x4E, 0x47], reason: 'es un PNG');
    }
    this.key = key;
  }

  Map<String, Object?>? get today => _day('2026-12-10');

  Map<String, Object?>? _day(String date) =>
      (content?['days'] as Map<String, Object?>?)?[date]
          as Map<String, Object?>?;
}

void main() {
  final now = DateTime(2026, 12, 10, 15);
  final today = LocalDate(2026, 12, 10);

  group('qué dice el widget', () {
    TransactionView expense(int major, {int inDays = 0}) => TransactionView(
      id: '$major',
      type: TransactionType.expense,
      date: today.addDays(inDays),
      description: 'Gasto $major',
      lines: [
        TransactionLine(
          accountId: 'a',
          accountName: 'Efectivo',
          amount: Money(-major * 100, 'COP'),
        ),
      ],
    );

    Map<String, Object?> build(
      List<TransactionView> transactions, {
      bool hide = false,
    }) => jsonDecode(
      TodayWidgetContent.build(
        transactions,
        today: today,
        mainCurrency: 'COP',
        hideAmounts: hide,
      ),
    ) as Map<String, Object?>;

    test('el total de todos, pero solo los 3 últimos en la lista', () {
      final content = build([
        for (var i = 1; i <= 5; i++) expense(i * 1000),
        expense(700, inDays: 2),
        expense(900, inDays: -1),
      ]);
      expect(content['zero'], r'$0');
      expect(content['days'], {
        '2026-12-10': {
          'count': 5,
          'total': r'$15.000',
          'rows': [
            {'name': 'Gasto 1000', 'amount': r'$1.000'},
            {'name': 'Gasto 2000', 'amount': r'$2.000'},
            {'name': 'Gasto 3000', 'amount': r'$3.000'},
          ],
        },
        // Para cuando llegue ese día.
        '2026-12-12': {
          'count': 1,
          'total': r'$700',
          'rows': [
            {'name': 'Gasto 700', 'amount': r'$700'},
          ],
        },
      });
    });

    test('con los montos ocultos no sale ninguna cifra', () {
      final content = build([expense(12345), expense(67890)], hide: true);
      final day = (content['days']! as Map)['2026-12-10']! as Map;
      expect(day['total'], '••••');
      expect((day['rows'] as List).map((r) => (r as Map)['amount']), [
        '••••',
        '••••',
      ]);
    });
  });

  group('con la app', () {
    late AppDatabase db;
    late FakeWidgetBridge bridge;

    setUp(() async {
      db = createTestDatabase();
      await fundCash(db);
      bridge = FakeWidgetBridge();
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
            ...securityOverrides(),
            notificationSchedulerProvider.overrideWithValue(
              FakeNotificationScheduler(),
            ),
            widgetBridgeProvider.overrideWithValue(bridge),
            clockProvider.overrideWithValue(FixedClock(now)),
          ],
          child: const FinanzasApp(),
        ),
      );
      await tester.pumpAndSettle();
      await skipOnboarding(tester);
      await settleBackgroundTasks(tester);
      return ProviderScope.containerOf(
        tester.element(find.byType(Scaffold).first),
      );
    }

    /// El avatar se dibuja fuera del reloj simulado.
    Future<void> settleAvatar(WidgetTester tester) async {
      for (var i = 0; i < 5; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 200)),
        );
        await tester.pump();
      }
    }

    testWidgets('se actualiza al registrar, editar y eliminar un gasto', (
      tester,
    ) async {
      final container = await pumpHome(tester);
      await settleAvatar(tester);
      expect(bridge.content, isNotNull);
      expect(bridge.today, isNull, reason: 'aún no hay gastos');

      final ledger = container.read(ledgerRepositoryProvider);
      final String account = (await tester.runAsync(
        () => db
            .customSelect("SELECT id FROM accounts WHERE name = 'Efectivo'")
            .getSingle(),
      ))!.read('id');
      final String category = (await tester.runAsync(
        () => db
            .customSelect(
              "SELECT id FROM categories WHERE kind = 'expense' LIMIT 1",
            )
            .getSingle(),
      ))!.read('id');
      ExpenseDraft draft(int major) => ExpenseDraft(
        date: today,
        amount: Money(major * 100, 'COP'),
        accountId: account,
        categoryId: category,
        description: 'Almuerzo',
      );
      final id = (await tester.runAsync(() => ledger.record(draft(22000))))!;
      await settleBackgroundTasks(tester);
      await settleAvatar(tester);
      expect(bridge.today?['total'], r'$22.000');

      await tester.runAsync(() => ledger.update(id, draft(25000)));
      await settleBackgroundTasks(tester);
      await settleAvatar(tester);
      expect(bridge.today?['total'], r'$25.000');

      // Con la app cerrada, lo mismo.
      bridge.content = null;
      await tester.runAsync(() => refreshTodayWidget(container));
      expect(bridge.today?['total'], r'$25.000');

      await tester.runAsync(() => ledger.delete(id));
      await settleBackgroundTasks(tester);
      await settleAvatar(tester);
      expect(bridge.today, isNull);
    });

    testWidgets('con un widget puesto se gana "A un toque" (D111)', (
      tester,
    ) async {
      await pumpHome(tester);
      expect(await earnedCount(tester, db, Achievement.oneTap), 0);
      // Lo pone fuera de la app y vuelve: se mira al volver al frente.
      bridge.pinned = true;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(await earnedCount(tester, db, Achievement.oneTap), 1);
      expect(find.text('¡Ganaste un logro! 📱 A un toque'), findsOneWidget);
    });

    testWidgets('si ya estaba puesto antes de esta versión, se reconoce sin '
        'celebrar', (tester) async {
      bridge.pinned = true;
      await pumpHome(tester);
      expect(await earnedCount(tester, db, Achievement.oneTap), 1);
      expect(find.byKey(const Key('home-achievement-bubble')), findsNothing);
    });

    testWidgets('dibuja el avatar, y otra vez si cambia', (tester) async {
      await pumpHome(tester);
      await settleAvatar(tester);
      final first = bridge.key;
      expect(first, startsWith('avatar:2:'));

      await tester.runAsync(
        () => db
            .update(db.userProfileTable)
            .write(
              const UserProfileTableCompanion(
                avatarKey: Value('avatar:2:female_curly:4:4:3'),
              ),
            ),
      );
      await settleBackgroundTasks(tester);
      await settleAvatar(tester);
      expect(bridge.key, startsWith('avatar:2:female_curly:4:4:3'));
    });
  });
}

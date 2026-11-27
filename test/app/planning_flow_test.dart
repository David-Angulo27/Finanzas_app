import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_budget_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');

/// Deja terminar la sincronización de notificaciones: la espera que agrupa
/// cambios (reloj simulado) y las consultas a SQLite que hace por detrás, que
/// con el reloj simulado de las pruebas de widgets no avanzan solas.
Future<void> settleNotifications(WidgetTester tester) async {
  Future<void> realWait() => tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await realWait();
  await tester.pump(const Duration(seconds: 3));
  await realWait();
  await tester.pumpAndSettle();
}

void main() {
  late AppDatabase db;
  late FakeNotificationScheduler notifications;
  late String budgetId;

  setUp(() async {
    db = createTestDatabase();
    notifications = FakeNotificationScheduler();
    final bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(3000000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    String cat(String name) => cats.firstWhere((c) => c.name == name).id;

    await DriftRecurringRepository(db, DriftLedgerRepository(db)).create(
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(1500000),
        accountId: bank,
        categoryId: cat('Vivienda'),
        description: 'Arriendo',
        frequency: RecurrenceFrequency.monthly,
        startDate: LocalDate(2026, 11, 20),
      ),
    );
    budgetId = await DriftBudgetRepository(
      db,
    ).create(BudgetInput(categoryId: cat('Alimentación'), limit: cop(100000)));
  });
  tearDown(() => db.close());

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          notificationSchedulerProvider.overrideWithValue(notifications),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 11, 26, 10)),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Omitir por ahora'));
    await tester.pumpAndSettle();
    await settleNotifications(tester);
  }

  testWidgets('confirmar el arriendo con el importe real desde Inicio', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.text('Por confirmar (1)'), findsOneWidget);
    // Se programó el recordatorio del próximo arriendo (20 dic, 9:00).
    expect(
      notifications.scheduled.map((r) => r.at),
      contains(DateTime(2026, 12, 20, 9)),
    );

    await tester.tap(find.text('Arriendo'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('occurrence-amount')),
      '1450000',
    );
    await tester.tap(find.text('Registrar').last);
    await tester.pumpAndSettle();

    expect(find.textContaining('Por confirmar'), findsNothing);
    expect(find.text(r'$1.550.000'), findsWidgets); // 3.000.000 − 1.450.000
  });

  testWidgets('el presupuesto avisa una sola vez al llegar al 80 %', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.text('Presupuestos del mes'), findsOneWidget);

    Future<void> spend(String amount) async {
      await tester.tap(find.text('Registrar').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('amount')), amount);
      await tester.tap(find.text('🍽️ Alimentación'));
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();
      await settleNotifications(tester);
    }

    await spend('85000');
    expect(find.textContaining('85 %'), findsOneWidget);
    expect(notifications.shown.map((a) => a.key), [
      'budget:$budgetId:2026-11:warning',
    ]);

    await spend('5000');
    expect(notifications.shown, hasLength(1), reason: 'no se repite');
  });
}

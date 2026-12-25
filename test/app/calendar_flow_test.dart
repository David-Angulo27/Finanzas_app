import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/achievements.dart';
import '../helpers/fake_calendar.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');

/// "Agregar al calendario" en los pagos recurrentes (D86).
void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
    final ledger = DriftLedgerRepository(db);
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
    final recurring = DriftRecurringRepository(db, ledger);
    await recurring.create(
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(1500000),
        accountId: bank,
        categoryId: cat('Vivienda'),
        description: 'Arriendo',
        frequency: RecurrenceFrequency.monthly,
        startDate: LocalDate(2026, 12, 5),
      ),
    );
    await recurring.create(
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(90000),
        accountId: bank,
        categoryId: cat('Vivienda'),
        description: 'Seguro',
        frequency: RecurrenceFrequency.monthly,
        startDate: LocalDate(2026, 12, 31),
      ),
    );
    await recurring.create(
      RecurringInput(
        type: TransactionType.income,
        amount: cop(4000000),
        accountId: bank,
        categoryId: cat('Trabajo'),
        description: 'Salario',
        frequency: RecurrenceFrequency.monthly,
        startDate: LocalDate(2026, 12, 15),
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> openRecurring(
    WidgetTester tester,
    FakeCalendarBridge calendar,
  ) async {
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
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 11, 26, 10)),
          ),
          calendarBridgeProvider.overrideWithValue(calendar),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    await tester.tap(find.byKey(const Key('quick-recurring')));
    await tester.pumpAndSettle();
  }

  Future<void> openRule(WidgetTester tester, String name) async {
    await tester.tap(find.text(name));
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    // Sin el cursor en un campo: si no, el editor vuelve a desplazarse a él.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  testWidgets('uno nuevo se guarda y va al calendario de una vez (D98)', (
    tester,
  ) async {
    final calendar = FakeCalendarBridge();
    await openRecurring(tester, calendar);
    await tester.tap(find.text('Nuevo recurrente'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('recurring-amount')), '80000');
    await tester.enterText(
      find.byKey(const Key('recurring-description')),
      'Gym',
    );
    final account = find.byType(DropdownButtonFormField<String>).first;
    await tapVisible(tester, account);
    await tester.tap(find.text('Bancolombia').last);
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byType(ChoiceChip).first);
    // Antes de guardar, el de siempre no está: el pago aún no existe.
    expect(find.byKey(const Key('add-to-calendar')), findsNothing);
    await tapVisible(tester, find.byKey(const Key('save-to-calendar')));

    await tester.tap(find.byKey(const Key('open-calendar')));
    await tester.pumpAndSettle();
    expect(calendar.events.single.title, 'Pago: Gym');
    await settleBackgroundTasks(tester);
    // Quedó guardado.
    final rules = await tester.runAsync(
      () => DriftRecurringRepository(
        db,
        DriftLedgerRepository(db),
      ).watchRules().first,
    );
    expect(rules!.map((r) => r.title), contains('Gym'));
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.autopilot), 1);
    expect(await earnedCount(tester, db, Achievement.inCalendar), 1);
  });

  testWidgets('abre el calendario con el pago, sin monto salvo que se pida', (
    tester,
  ) async {
    final calendar = FakeCalendarBridge();
    await openRecurring(tester, calendar);
    await openRule(tester, 'Arriendo');

    await tapVisible(tester, find.byKey(const Key('add-to-calendar')));
    expect(find.text('Pago: Arriendo'), findsOneWidget);
    expect(find.text('Una sola vez'), findsNothing);
    final amountSwitch = tester.widget<SwitchListTile>(
      find.byKey(const Key('calendar-amount')),
    );
    expect(amountSwitch.value, isFalse);

    await tester.tap(find.byKey(const Key('open-calendar')));
    await tester.pumpAndSettle();
    expect(calendar.events.single.title, 'Pago: Arriendo');
    expect(calendar.events.single.date, LocalDate(2026, 12, 5));
    expect(calendar.events.single.description, isNot(contains(r'$')));
    expect(
      calendar.events.single.recurrence?.toRRule(),
      'FREQ=MONTHLY;BYMONTHDAY=5',
    );
    // La hoja se cerró; el editor sigue abierto.
    expect(find.text('Agregar al calendario'), findsOneWidget);
    expect(find.byKey(const Key('open-calendar')), findsNothing);

    // Otra vez, ahora con el monto: el interruptor vuelve apagado.
    await tapVisible(tester, find.byKey(const Key('add-to-calendar')));
    await tester.tap(find.byKey(const Key('calendar-amount')));
    await tester.pumpAndSettle();
    expect(find.text(r'Monto: $1.500.000'), findsOneWidget);
    await tester.tap(find.byKey(const Key('open-calendar')));
    await tester.pumpAndSettle();
    expect(calendar.events.last.description, contains(r'Monto: $1.500.000'));
    expect(calendar.events.last.description, isNot(contains('Bancolombia')));
  });

  testWidgets('un pago del 31 va una sola vez y la hoja lo explica', (
    tester,
  ) async {
    final calendar = FakeCalendarBridge();
    await openRecurring(tester, calendar);
    await openRule(tester, 'Seguro');
    await tapVisible(tester, find.byKey(const Key('add-to-calendar')));
    expect(find.text('Una sola vez'), findsOneWidget);
    expect(find.textContaining('desde tu calendario'), findsOneWidget);
    await tester.tap(find.byKey(const Key('open-calendar')));
    await tester.pumpAndSettle();
    expect(calendar.events.single.date, LocalDate(2026, 12, 31));
    expect(calendar.events.single.recurrence, isNull);
  });

  testWidgets('sin app de calendario, lo dice con calma', (tester) async {
    await openRecurring(tester, FakeCalendarBridge(hasApp: false));
    await openRule(tester, 'Arriendo');
    await tapVisible(tester, find.byKey(const Key('add-to-calendar')));
    await tester.tap(find.byKey(const Key('open-calendar')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('No encontramos una app de calendario'),
      findsOneWidget,
    );
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.inCalendar), 0);
  });

  testWidgets('no aparece en los ingresos', (tester) async {
    await openRecurring(tester, FakeCalendarBridge());
    await openRule(tester, 'Salario');
    expect(find.byKey(const Key('add-to-calendar')), findsNothing);
  });

  testWidgets('no aparece donde el teléfono no lo permite (iOS 15 y 16)', (
    tester,
  ) async {
    await openRecurring(tester, FakeCalendarBridge(available: false));
    await openRule(tester, 'Arriendo');
    expect(find.byKey(const Key('add-to-calendar')), findsNothing);
  });
}

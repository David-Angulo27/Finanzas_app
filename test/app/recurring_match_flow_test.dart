import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/features/home/presentation/home_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

final now = DateTime(2026, 12, 9, 20, 16);

void main() {
  late AppDatabase db;
  late FakeCaptureBridge bridge;
  late DriftRecurringRepository recurring;
  late String bank;
  late String fun;
  late String rule;

  setUp(() async {
    db = createTestDatabase();
    bridge = FakeCaptureBridge()..allowed = true;
    recurring = DriftRecurringRepository(db, DriftLedgerRepository(db));
    await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
    bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Ahorros',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: Money.major(1000000, 'COP'),
        openingDate: LocalDate(2026, 1, 1),
        lastDigits: '5678',
      ),
    );
    fun = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Entretenimiento').id;
  });
  tearDown(() => db.close());

  Future<String> addRule(String description, int amount, int day) =>
      recurring.create(
        RecurringInput(
          type: TransactionType.expense,
          amount: Money.major(amount, 'COP'),
          accountId: bank,
          categoryId: fun,
          description: description,
          frequency: RecurrenceFrequency.monthly,
          startDate: LocalDate(2026, 12, day),
        ),
      );

  Future<List<Map<String, Object?>>> rows(String sql) async => [
    for (final r in await db.customSelect(sql).get()) r.data,
  ];

  Future<void> pumpHome(WidgetTester tester) async {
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
          clockProvider.overrideWithValue(FixedClock(now)),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
  }

  Future<void> openInbox(WidgetTester tester) async {
    await showOnHome(tester, find.byKey(const Key('capture-inbox')));
    await tester.tap(find.byKey(const Key('capture-inbox')));
    await tester.pumpAndSettle();
  }

  Future<void> sms(WidgetTester tester, String merchant, String amount) async {
    bridge.arrive(
      RawCapture(
        source: CaptureSource.sms,
        text:
            'Banco: Compraste \$$amount en $merchant con tu T.Deb *5678 el '
            '09/12/2026 20:15.',
        sender: '85540',
        receivedAt: now,
      ),
    );
    await settleBackgroundTasks(tester);
  }

  testWidgets('"Sí, es el mismo": un solo gasto, y sale de las dos bandejas', (
    tester,
  ) async {
    rule = await addRule('Netflix', 44900, 8);
    await pumpHome(tester);
    await showOnHome(tester, find.text('Por confirmar (1)'));
    await tester.drag(find.byType(HomePage), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await openInbox(tester);
    await sms(tester, 'NETFLIX.COM', '44.900');
    expect(
      find.text(
        'Este cobro parece ser tu pago recurrente Netflix programado para el '
        '08/12. ¿Es el mismo?',
      ),
      findsOneWidget,
    );
    expect(find.text('Confirmar'), findsNothing);
    expect(await rows('SELECT * FROM transactions'), isEmpty);

    await tester.tap(find.text('Sí, es el mismo'));
    await settleBackgroundTasks(tester);
    expect(find.text('Nada por revisar'), findsOneWidget);
    final tx = (await rows('SELECT * FROM transactions')).single;
    expect(tx['recurring_rule_id'], rule);
    expect(tx['date'], '2026-12-09');
    final next = await rows('SELECT next_date FROM recurring_rules');
    expect(next.single['next_date'], '2027-01-08');

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.textContaining('Por confirmar ('), findsNothing);
    await settleBackgroundTasks(tester);
  });

  testWidgets('otro importe y otro nombre: se elige y se recuerda', (
    tester,
  ) async {
    rule = await addRule('Netflix', 44900, 9);
    await pumpHome(tester);
    await openInbox(tester);
    await sms(tester, 'NFLX', '46.900');
    await tester.tap(find.text('Sí, es el mismo'));
    await tester.pumpAndSettle();
    expect(
      find.text(
        r'Te cobraron $2.000 más de lo programado. ¿Cuánto registramos?',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Lo programado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar').last);
    await settleBackgroundTasks(tester);
    expect(find.text('¿Recordar que "NFLX" es Netflix?'), findsOneWidget);
    await tester.tap(find.text('Recordar'));
    await settleBackgroundTasks(tester);

    final entry = (await rows('SELECT amount FROM entries')).single;
    expect(entry['amount'], -4490000);
    final alias = (await rows('SELECT * FROM recurring_aliases')).single;
    expect((alias['rule_id'], alias['alias']), (rule, 'nflx'));
    await settleBackgroundTasks(tester);
  });

  testWidgets(
    '"No, es otro gasto": se confirma aparte y no vuelve a preguntar',
    (tester) async {
      rule = await addRule('Netflix', 44900, 12);
      await pumpHome(tester);
      await openInbox(tester);
      await sms(tester, 'NETFLIX.COM', '44.900');
      await tester.tap(find.text('No, es otro gasto'));
      await settleBackgroundTasks(tester);
      expect(find.textContaining('¿Es el mismo?'), findsNothing);
      await tester.tap(find.text('Confirmar'));
      await settleBackgroundTasks(tester);

      final tx = (await rows('SELECT * FROM transactions')).single;
      expect(tx['recurring_rule_id'], null);
      final next = await rows('SELECT next_date FROM recurring_rules');
      expect(next.single['next_date'], '2026-12-12');
    },
  );

  testWidgets('si el recurrente ya se registró, avisa del duplicado', (
    tester,
  ) async {
    rule = await addRule('Netflix', 44900, 8);
    await recurring.confirm(rule, LocalDate(2026, 12, 8));
    await pumpHome(tester);
    await openInbox(tester);
    await sms(tester, 'NETFLIX.COM', '44.900');
    expect(
      find.textContaining('Ya registraste este recurrente: Netflix'),
      findsOneWidget,
    );
    expect(find.text('Confirmar'), findsNothing);
    await tester.tap(find.text('Es otro'));
    await settleBackgroundTasks(tester);
    expect(find.textContaining('Ya registraste'), findsNothing);
    expect(find.textContaining('parecido registrado'), findsNothing);
    expect(find.text('Confirmar'), findsOneWidget);
  });

  testWidgets('varios candidatos: se elige cuál', (tester) async {
    await addRule('Netflix', 44900, 9);
    final gym = await addRule('Gimnasio', 44900, 9);
    await pumpHome(tester);
    await openInbox(tester);
    await sms(tester, 'CORPORACION XY', '44.900');
    expect(find.textContaining('uno de tus recurrentes'), findsOneWidget);
    await tester.tap(find.text('Elegir cuál'));
    await tester.pumpAndSettle();
    expect(find.text('¿Cuál es?'), findsOneWidget);
    await tester.tap(find.text('Gimnasio'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar').last);
    await settleBackgroundTasks(tester);
    await tester.tap(find.text('Cancelar'));
    await settleBackgroundTasks(tester);
    final tx = (await rows('SELECT * FROM transactions')).single;
    expect(tx['recurring_rule_id'], gym);
    expect(await rows('SELECT * FROM recurring_aliases'), isEmpty);
  });

  testWidgets('con un pago anterior pendiente, primero hay que resolverlo', (
    tester,
  ) async {
    rule = await recurring.create(
      RecurringInput(
        type: TransactionType.expense,
        amount: Money.major(44900, 'COP'),
        accountId: bank,
        categoryId: fun,
        description: 'Netflix',
        frequency: RecurrenceFrequency.monthly,
        startDate: LocalDate(2026, 11, 9),
      ),
    );
    await pumpHome(tester);
    await openInbox(tester);
    await sms(tester, 'NETFLIX.COM', '44.900');
    await tester.tap(find.text('Sí, es el mismo'));
    await tester.pumpAndSettle();
    expect(find.text('Hay un pago anterior por confirmar'), findsOneWidget);
    await tester.tap(find.text('Revisarlo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Omitir esta vez'));
    await settleBackgroundTasks(tester);
    expect(await rows('SELECT * FROM transactions'), isEmpty);
    await tester.tap(find.text('Sí, es el mismo'));
    await settleBackgroundTasks(tester);
    expect(await rows('SELECT * FROM transactions'), hasLength(1));
  });

  testWidgets('los otros nombres se ven y se quitan en el recurrente', (
    tester,
  ) async {
    rule = await addRule('Netflix', 44900, 12);
    await DriftCaptureSettingsRepository(db).saveRecurringAlias(rule, 'NFLX');
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('quick-recurring')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Netflix'));
    await tester.pumpAndSettle();
    final add = find.byKey(const Key('add-alias'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'DLO*Netflix Intl');
    await tester.tap(find.widgetWithText(FilledButton, 'Agregar'));
    await tester.pumpAndSettle();
    expect(find.text('netflix intl'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.widgetWithText(InputChip, 'nflx'),
        matching: find.byTooltip('Quitar'),
      ),
    );
    await tester.pumpAndSettle();
    final left = await rows('SELECT alias FROM recurring_aliases');
    expect([for (final r in left) r['alias']], ['netflix intl']);
    await settleBackgroundTasks(tester);
  });
}

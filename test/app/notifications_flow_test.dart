import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/drive_backup.dart';
import 'package:finanzas_app/app/sheets_export.dart';
import 'package:finanzas_app/app/theme/capture_colors.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/notifications/drift_notification_preferences.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/backup/drive_backup.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/generic_extractor.dart';
import 'package:finanzas_app/domain/capture/merchant_catalog.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/domain/reminders/notification_preferences.dart';
import 'package:finanzas_app/domain/reminders/reminder_planner.dart';
import 'package:finanzas_app/domain/sheets/sheets_export.dart';
import 'package:finanzas_app/features/backup/presentation/backup_page.dart';
import 'package:finanzas_app/features/budgets/presentation/budgets_page.dart';
import 'package:finanzas_app/features/capture/presentation/capture_words_page.dart';
import 'package:finanzas_app/features/capture/presentation/detected_page.dart';
import 'package:finanzas_app/features/home/presentation/home_page.dart';
import 'package:finanzas_app/features/notifications/presentation/notifications_page.dart';
import 'package:finanzas_app/features/recurring/presentation/recurring_page.dart';
import 'package:finanzas_app/features/sheets/presentation/sheets_export_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Jueves.
final now = DateTime(2026, 12, 10, 20, 16);

void main() {
  late AppDatabase db;
  late FakeCaptureBridge bridge;
  late FakeNotificationScheduler system;
  late String bank;

  setUp(() async {
    db = createTestDatabase();
    bridge = FakeCaptureBridge()
      ..allowed = true
      ..smsAllowed = true;
    system = FakeNotificationScheduler();
    await turnOnCapture(db);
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
  });
  tearDown(() => db.close());

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');

  Future<String> categoryId(String name) async =>
      (await DriftCategoryRepository(
        db,
      ).watchAll().first).firstWhere((c) => c.name == name).id;

  Future<void> addRecurring(String name, int amount) async =>
      DriftRecurringRepository(db, DriftLedgerRepository(db)).create(
        RecurringInput(
          type: TransactionType.expense,
          amount: Money.major(amount, 'COP'),
          accountId: bank,
          categoryId: await categoryId('Entretenimiento'),
          description: name,
          frequency: RecurrenceFrequency.monthly,
          startDate: LocalDate(2026, 12, 8),
        ),
      );

  Future<void> addExpenses(int n) async {
    final food = await categoryId('Alimentación');
    await DriftLedgerRepository(db).recordAll([
      for (var i = 0; i < n; i++)
        ExpenseDraft(
          date: LocalDate(2026, 11, 20),
          amount: Money.major(5000, 'COP'),
          accountId: bank,
          categoryId: food,
          description: 'Gasto $i',
        ),
    ]);
  }

  Future<void> pumpHome(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(),
          notificationSchedulerProvider.overrideWithValue(system),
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

  Future<void> sms(
    WidgetTester tester, {
    String merchant = 'RAPPI',
    String amount = '45.900',
  }) async {
    bridge.arrive(
      RawCapture(
        source: CaptureSource.sms,
        text:
            'Banco: Compraste \$$amount en $merchant con tu T.Deb *5678 el '
            '10/12/2026 20:15.',
        sender: '85540',
        receivedAt: now,
      ),
    );
    // Leerlo, guardarlo y avisar son varias consultas seguidas.
    await settleBackgroundTasks(tester);
    await settleBackgroundTasks(tester);
  }

  /// La isla de navegación tapa lo de abajo.
  Future<void> scroll(WidgetTester tester, double dy) async {
    await tester.drag(
      find.descendant(
        of: find.byType(NotificationsPage),
        matching: find.bySubtype<ListView>(),
      ),
      Offset(0, dy),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openNotifications(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('notification-bell')));
    await tester.pumpAndSettle();
    expect(find.byType(NotificationsPage), findsOneWidget);
  }

  testWidgets('"Confirmar" en el aviso registra el gasto, una sola vez', (
    tester,
  ) async {
    await pumpHome(tester);
    await sms(tester);
    final notice = bridge.notices.values.single;
    expect(notice.title, '📱 Gasto detectado por SMS');
    expect(notice.body, r'$45.900 en RAPPI · Ahorros · Alimentación');
    expect(notice.canConfirm, isTrue);
    expect(await count('transactions'), 0);

    bridge
      ..tapConfirm(notice.id)
      ..tapConfirm(notice.id);
    await settleBackgroundTasks(tester);
    expect(await count('transactions'), 1);
    expect(bridge.notices, isEmpty);
    expect(
      bridge.results.single,
      r'Gasto registrado: $45.900 en RAPPI · Ahorros',
    );
  });

  testWidgets('si parece un recurrente, "Confirmar" no lo registra', (
    tester,
  ) async {
    await tester.runAsync(() => addRecurring('Netflix', 44900));
    await pumpHome(tester);
    await sms(tester, merchant: 'NETFLIX', amount: '44.900');
    final notice = bridge.notices.values.single;
    expect(notice.title, '⚠️ Posible pago de tu recurrente Netflix');

    // El aviso pudo quedar de antes de crear el recurrente.
    bridge.tapConfirm(notice.id);
    await settleBackgroundTasks(tester);
    expect(await count('transactions'), 0);
    expect(bridge.results.single, startsWith('No se confirmó'));
  });

  testWidgets('apagar los avisos no apaga la captura', (tester) async {
    await tester.runAsync(
      () =>
          DriftNotificationPreferences(db)
              .save(const NotificationPreferences(sms: false)),
    );
    await pumpHome(tester);
    await sms(tester);
    expect(bridge.notices, isEmpty);
    expect(await count('detected_transactions'), 1);

    await tester.runAsync(
      () => DriftProfileRepository(db).setNotificationsEnabled(enabled: false),
    );
    await settleBackgroundTasks(tester);
    await tester.runAsync(
      () =>
          DriftNotificationPreferences(db)
              .save(const NotificationPreferences()),
    );
    await sms(tester, merchant: 'EXITO', amount: '30.000');
    expect(bridge.notices, isEmpty);
    expect(await count('detected_transactions'), 2);
  });

  testWidgets('lo que sale de la bandeja pierde su aviso', (tester) async {
    await pumpHome(tester);
    await sms(tester);
    expect(bridge.notices, hasLength(1));
    await tester.runAsync(
      () => db.customUpdate(
        "UPDATE detected_transactions SET status = 'discarded'",
        updates: {db.detectedTransactionTable},
      ),
    );
    await settleBackgroundTasks(tester);
    expect(bridge.notices, isEmpty);
  });

  testWidgets('tocar el aviso abre ese pendiente', (tester) async {
    await pumpHome(tester);
    await sms(tester);
    bridge.openedNotice = bridge.notices.keys.single;
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await settleBackgroundTasks(tester);
    final page = tester.widget<DetectedPage>(find.byType(DetectedPage));
    expect(page.focusId, isNotNull);
    expect(find.text('RAPPI'), findsOneWidget);
    expect(bridge.notices, isEmpty);
  });

  testWidgets('la campana cuenta lo pendiente, en violeta si es detectado', (
    tester,
  ) async {
    Badge bell() => tester.widget<Badge>(
      find.descendant(
        of: find.byKey(const Key('notification-bell')),
        matching: find.byType(Badge),
      ),
    );
    await pumpHome(tester);
    expect(bell().isLabelVisible, isFalse);
    await openNotifications(tester);
    expect(find.textContaining('Estás al día'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    await tester.runAsync(() => addRecurring('Gimnasio', 90000));
    await settleBackgroundTasks(tester);
    expect(find.byTooltip('Notificaciones: 1 por revisar'), findsOneWidget);
    expect(bell().backgroundColor, isNot(CaptureColors.light.accent));

    await sms(tester);
    expect(find.byTooltip('Notificaciones: 2 por revisar'), findsOneWidget);
    expect(bell().backgroundColor, CaptureColors.light.accent);

    await openNotifications(tester);
    await tester.tap(find.byKey(const Key('pending-detected')));
    await tester.pumpAndSettle();
    expect(find.byType(DetectedPage), findsOneWidget);
  });

  testWidgets('la copia se recuerda cada semana, el día y la hora elegidos', (
    tester,
  ) async {
    await tester.runAsync(() => addExpenses(10));
    await pumpHome(tester);
    Reminder backup() =>
        system.scheduled.singleWhere((r) => r.kind == ReminderKind.backup);
    expect(backup().at, DateTime(2026, 12, 13, 19));
    expect(backup().repeatsWeekly, isTrue);
    expect(find.byKey(const Key('home-backup-reminder')), findsOneWidget);

    await openNotifications(tester);
    await scroll(tester, -600);
    await tester.tap(find.byKey(const Key('backup-weekday')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sábado').last);
    await settleBackgroundTasks(tester);
    expect(backup().at, DateTime(2026, 12, 12, 19));

    await tester.tap(find.byKey(const Key('backup-time')));
    await tester.pumpAndSettle();
    expect(find.byType(TimePickerDialog), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Copia de seguridad'));
    await settleBackgroundTasks(tester);
    expect(system.scheduled, isEmpty);
    expect(find.byKey(const Key('backup-time')), findsNothing);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('home-backup-reminder')), findsNothing);
  });

  testWidgets('los recurrentes se apagan sin apagar lo demás', (tester) async {
    await tester.runAsync(() async {
      await addRecurring('Gimnasio', 90000);
      await addExpenses(10);
    });
    await pumpHome(tester);
    expect(
      system.scheduled.map((r) => r.kind),
      contains(ReminderKind.recurring),
    );
    await openNotifications(tester);
    await scroll(tester, -600);
    await tester.tap(find.text('Recurrentes por confirmar'));
    await settleBackgroundTasks(tester);
    expect(system.scheduled.map((r) => r.kind), [ReminderKind.backup]);

    await scroll(tester, 900);
    // Todo apagado: no se puede tocar ningún otro.
    await tester.tap(find.byKey(const Key('notifications-enabled')));
    await settleBackgroundTasks(tester);
    expect(system.scheduled, isEmpty);
    expect(
      tester
          .widget<SwitchListTile>(
            find.widgetWithText(SwitchListTile, 'De tu banco'),
          )
          .onChanged,
      isNull,
    );
  });

  testWidgets('avisa si el teléfono las tiene bloqueadas', (tester) async {
    system.allowed = false;
    await pumpHome(tester);
    await openNotifications(tester);
    await tester.tap(find.byKey(const Key('notifications-blocked')));
    await tester.pumpAndSettle();
    // Todavía se puede preguntar: se explica y luego pregunta el teléfono.
    expect(find.text('¿Quieres que te avisemos?'), findsOneWidget);
    expect(system.permissionRequests, 0);
    system.grants = false;
    await tester.tap(find.text('Continuar'));
    await settleBackgroundTasks(tester);
    expect(system.permissionRequests, 1);

    // Dijo que no: ya solo se cambia en los ajustes.
    await tester.tap(find.byKey(const Key('notifications-blocked')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Abrir ajustes'));
    await settleBackgroundTasks(tester);
    expect(system.settingsOpened, 1);
  });

  testWidgets('cada aviso abre lo suyo al tocarlo', (tester) async {
    await pumpHome(tester);
    Future<void> tap(ReminderTarget target) async {
      system.tapped.add(target);
      await tester.pumpAndSettle();
    }

    await tap(const ReminderTarget(ReminderPlace.budgets));
    expect(find.byType(BudgetsPage), findsOneWidget);
    // La hoja de Google Sheets que no se encontró: su pantalla.
    await tap(
      sheetsExportAlert(
        const SheetsExportState(lastProblem: SheetsProblem.sheetMissing),
      ).target,
    );
    expect(find.byType(SheetsExportPage), findsOneWidget);
    // Las copias en Drive que fallan: Copias de seguridad.
    await tap(driveBackupAlert(const DriveBackupState()).target);
    expect(find.byType(BackupPage), findsOneWidget);
    await tap(const ReminderTarget(ReminderPlace.recurring));
    expect(find.byType(RecurringPage), findsOneWidget);
    // Un aviso que no se entiende abre Inicio.
    await tap(ReminderTarget.decode('otra-cosa'));
    expect(find.byType(HomePage), findsOneWidget);
  });

  testWidgets('palabras clave: apagar una de la app y agregar otra', (
    tester,
  ) async {
    final settings = DriftCaptureSettingsRepository(db);
    Future<List<CaptureKeyword>> words() async =>
        (await tester.runAsync(() => settings.watchKeywords().first))!;
    await pumpHome(tester);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('capture-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('capture-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Formatos y palabras clave'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Formatos y palabras clave'));
    await settleBackgroundTasks(tester);
    await tester.scrollUntilVisible(
      find.text('Google Wallet'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(CaptureWordsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.drag(find.byType(CaptureWordsPage), const Offset(0, 3000));
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilterChip, 'cargo'));
    await settleBackgroundTasks(tester);
    expect((await words()).single.word, 'cargo');
    expect((await words()).single.isActive, isFalse);
    await tester.tap(find.widgetWithText(FilterChip, 'cargo'));
    await settleBackgroundTasks(tester);
    expect(await words(), isEmpty);

    // La lista es larga: se baja hasta el botón de agregar.
    await tester.scrollUntilVisible(
      find.byKey(const Key('add-keyword')),
      300,
      scrollable: find
          .descendant(
            of: find.byType(CaptureWordsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-keyword')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('keyword')), ' Cobró ');
    await tester.tap(find.text('Agregar'));
    await settleBackgroundTasks(tester);
    expect((await words()).single.word, 'cobro');
    await tester.drag(find.byType(CaptureWordsPage), const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(InputChip, 'cobro'), findsOneWidget);

    // La lista es larga: se baja hasta el botón de agregar.
    await tester.scrollUntilVisible(
      find.byKey(const Key('add-keyword')),
      300,
      scrollable: find
          .descendant(
            of: find.byType(CaptureWordsPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-keyword')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('keyword')), '12');
    await tester.tap(find.text('Agregar'));
    await settleBackgroundTasks(tester);
    expect(find.textContaining('al menos 3 letras'), findsOneWidget);
    expect(await words(), hasLength(1));
  });

  testWidgets('comercios: cambiar la categoría u olvidarlo', (tester) async {
    final settings = DriftCaptureSettingsRepository(db);
    late String transport;
    await tester.runAsync(() async {
      transport = await categoryId('Transporte');
      await settings.saveMerchantRule(
        MerchantRule(
          merchantKey: 'rappi',
          name: 'Rappi',
          categoryId: await categoryId('Alimentación'),
          accountId: bank,
        ),
      );
    });
    Future<List<MerchantRule>> rules() async =>
        (await tester.runAsync(() => settings.watchMerchantRules().first))!;
    await pumpHome(tester);
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('capture-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('capture-settings')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Comercios que recuerda'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Comercios que recuerda'));
    await settleBackgroundTasks(tester);
    expect(find.textContaining('Alimentación · Ahorros'), findsOneWidget);

    await tester.tap(find.text('Rappi'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('merchant-category')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Transporte').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await settleBackgroundTasks(tester);
    expect((await rules()).single.categoryId, transport);
    expect((await rules()).single.accountId, bank);

    await tester.tap(find.byTooltip('Olvidar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Olvidar'));
    await settleBackgroundTasks(tester);
    expect(await rules(), isEmpty);
  });
}

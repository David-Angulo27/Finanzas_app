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
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_settings.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/capture/presentation/auto_capture_page.dart';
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
  late String bank;

  setUp(() async {
    db = createTestDatabase();
    bridge = FakeCaptureBridge();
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

  Future<void> arrive(
    WidgetTester tester,
    CaptureSource source,
    String text, {
    DateTime? at,
  }) async {
    bridge.arrive(
      RawCapture(
        source: source,
        text: text,
        sender: source == CaptureSource.sms ? '85540' : null,
        receivedAt: at ?? now,
      ),
    );
    await settleBackgroundTasks(tester);
  }

  Future<void> openInbox(WidgetTester tester) async {
    await showOnHome(tester, find.byKey(const Key('capture-inbox')));
    await tester.tap(find.byKey(const Key('capture-inbox')));
    await tester.pumpAndSettle();
  }

  const sms =
      r'Banco: Compraste $45.900 en RAPPI con tu T.Deb *5678 el 09/12/2026 '
      '20:15.';
  const wallet = 'Rappi\n\$45.900 con Visa ••5678';

  testWidgets('encenderla explica el permiso, y apagarla deja de escuchar', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(bridge.wallet, isEmpty);
    expect(bridge.sms, isEmpty);

    await openInbox(tester);
    expect(find.textContaining('Automática (apagada): '), findsOneWidget);
    await tester.tap(find.text('Activar la automática'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.textContaining('marca de Google LLC'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(AutoCapturePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.drag(find.byType(AutoCapturePage), const Offset(0, 3000));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('capture-enabled')));
    await tester.pumpAndSettle();

    // Primero se explica; solo después se abre la pantalla del teléfono.
    expect(find.text('Qué no se lee'), findsOneWidget);
    expect(bridge.opened, 0);
    await tester.tap(find.text('Dar acceso'));
    await tester.pumpAndSettle();
    expect(bridge.opened, 1);
    expect(find.text('Detectar movimientos'), findsOneWidget);
    expect(find.text('Falta el permiso'), findsNothing);
    expect(bridge.wallet, {ListenedApps.wallet});
    expect(bridge.sms, contains('com.google.android.apps.messaging'));

    await tester.tap(find.widgetWithText(SwitchListTile, 'Google Wallet'));
    await tester.pumpAndSettle();
    expect(bridge.wallet, isEmpty);
    await tester.tap(find.byKey(const Key('capture-enabled')));
    await tester.pumpAndSettle();
    expect(bridge.sms, isEmpty);
    await settleBackgroundTasks(tester);
  });

  testWidgets('si se quita el permiso, avisa', (tester) async {
    await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
    await pumpHome(tester);
    await openInbox(tester);
    expect(find.textContaining('le falta el permiso'), findsOneWidget);
    expect(find.text('Dar el permiso'), findsOneWidget);
  });

  testWidgets('si el teléfono no la deja arrancar sola, avisa hasta que se '
      'arregle', (tester) async {
    bridge
      ..allowed = true
      ..connected = false
      ..autoStart = false;
    await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
    await pumpHome(tester);
    // Se intenta reconectar sin que nadie lo pida.
    expect(bridge.reconnections, greaterThan(0));
    await showOnHome(tester, find.byKey(const Key('capture-inbox')));
    expect(find.textContaining('puede detener la detección'), findsOneWidget);

    await openInbox(tester);
    expect(
      find.textContaining('Busca Hoymoni en "Autoinicio"'),
      findsOneWidget,
    );
    await tester.tap(find.text('Abrir Autoinicio'));
    await tester.pumpAndSettle();
    expect(bridge.autoStart, isTrue);
    expect(find.textContaining('Busca Hoymoni en "Autoinicio"'), findsNothing);
    expect(find.text('Abrir Autoinicio'), findsNothing);
  });

  testWidgets('si el teléfono la desconectó, avisa; al volver a la app se '
      'reconecta', (tester) async {
    bridge
      ..allowed = true
      ..connected = false;
    await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
    await pumpHome(tester);
    await openInbox(tester);
    expect(find.textContaining('detuvo la detección'), findsOneWidget);
    expect(find.text('Abrir el acceso'), findsOneWidget);

    final tries = bridge.reconnections;
    bridge.connected = true;
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
    expect(bridge.reconnections, greaterThan(tries));
    expect(find.textContaining('detuvo la detección'), findsNothing);
  });

  testWidgets('apagada o sin permiso, no se intenta reconectar', (
    tester,
  ) async {
    bridge.connected = false;
    await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
    await pumpHome(tester);
    expect(bridge.reconnections, 0);
    expect(find.textContaining('la detección'), findsNothing);
  });

  testWidgets('el mismo pago por SMS y Google Wallet es uno solo', (
    tester,
  ) async {
    bridge.allowed = true;
    await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
    await pumpHome(tester);
    await openInbox(tester);
    await arrive(tester, CaptureSource.googleWallet, wallet);
    expect(find.text('Google Wallet'), findsOneWidget);
    expect(await count('transactions'), 0);

    await arrive(tester, CaptureSource.sms, sms);
    expect(find.text('SMS'), findsOneWidget);
    expect(find.text('Google Wallet'), findsOneWidget);
    expect(await count('detected_transactions'), 1);

    // Otro SMS igual, minutos después, sí es otro pago.
    await arrive(
      tester,
      CaptureSource.sms,
      sms.replaceFirst('20:15', '20:19'),
      at: now.add(const Duration(minutes: 4)),
    );
    expect(await count('detected_transactions'), 2);

    // Una clave no deja rastro.
    await arrive(tester, CaptureSource.sms, 'Tu código de compra es 483920');
    expect(await count('detected_transactions'), 2);
  });

  testWidgets('apagada, no se lee nada', (tester) async {
    bridge.allowed = true;
    await pumpHome(tester);
    await arrive(tester, CaptureSource.sms, sms);
    expect(await count('detected_transactions'), 0);
  });

  testWidgets('si ya lo había anotado a mano, pregunta', (tester) async {
    bridge.allowed = true;
    await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
    await tester.runAsync(() async {
      final food = (await DriftCategoryRepository(
        db,
      ).watchAll().first).firstWhere((c) => c.name == 'Alimentación');
      await DriftLedgerRepository(db).record(
        ExpenseDraft(
          date: LocalDate(2026, 12, 9),
          amount: Money.major(45900, 'COP'),
          accountId: bank,
          categoryId: food.id,
          description: 'Almuerzo',
        ),
      );
    });
    await pumpHome(tester);
    await openInbox(tester);
    await arrive(tester, CaptureSource.sms, sms);
    expect(
      find.text(
        r'Ya tienes un gasto parecido registrado: Almuerzo, hoy, $45.900.',
      ),
      findsOneWidget,
    );
    expect(find.text('Confirmar'), findsNothing);

    await tester.tap(find.text('Es otro'));
    await tester.pumpAndSettle();
    expect(find.textContaining('parecido registrado'), findsNothing);
    expect(find.text('Confirmar'), findsOneWidget);

    await arrive(
      tester,
      CaptureSource.sms,
      sms.replaceFirst('20:15', '20:10'),
      at: now.add(const Duration(minutes: 1)),
    );
    await tester.tap(find.text('Es el mismo'));
    await tester.pumpAndSettle();
    expect(await count('transactions'), 1);
    expect(find.textContaining('parecido registrado'), findsNothing);
    await settleBackgroundTasks(tester);
  });
}

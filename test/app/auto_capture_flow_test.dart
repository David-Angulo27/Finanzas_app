import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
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
import 'package:finanzas_app/features/permissions/permission_texts.dart';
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
    expect(bridge.sms, isFalse);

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

    // Primero se explica; solo después pregunta el teléfono.
    expect(find.text(PermissionTexts.smsAccess.title), findsOneWidget);
    expect(bridge.smsAsked, 0);
    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();
    expect(bridge.smsAsked, 1);
    expect(find.text(PermissionTexts.captureAccess.title), findsOneWidget);
    expect(bridge.opened, 0);
    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();
    expect(bridge.opened, 1);
    expect(find.text('Detectar movimientos'), findsOneWidget);
    expect(find.text('Falta el permiso'), findsNothing);
    expect(bridge.wallet, {ListenedApps.wallet});
    expect(bridge.banks, isEmpty);
    expect(bridge.sms, isTrue);

    await tester.tap(find.widgetWithText(SwitchListTile, 'Google Wallet'));
    await tester.pumpAndSettle();
    expect(bridge.wallet, isEmpty);
    await tester.tap(find.byKey(const Key('capture-enabled')));
    await tester.pumpAndSettle();
    expect(bridge.sms, isFalse);

    // Lo que ya aceptó no se vuelve a explicar al encenderla otra vez.
    await tester.tap(find.byKey(const Key('capture-enabled')));
    await tester.pumpAndSettle();
    expect(bridge.smsAsked, 1);
    expect(bridge.sms, isTrue);
    await settleBackgroundTasks(tester);
  });

  Future<void> openSettings(WidgetTester tester) async {
    await pumpHome(tester);
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).first))
        .read(routerProvider)
        .go(Routes.capture);
    await tester.pumpAndSettle();
    expect(find.byType(AutoCapturePage), findsOneWidget);
  }

  Future<void> tapTile(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(
      finder,
      200,
      scrollable: find
          .descendant(
            of: find.byType(AutoCapturePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // Al centro: la barra de abajo tapa lo que apenas asoma.
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settleBackgroundTasks(tester);
  }

  testWidgets('importa una vez los mensajes de 90 días, sin repetir', (
    tester,
  ) async {
    RawCapture saved(String text, DateTime at, {DateTime? also}) => RawCapture(
      source: CaptureSource.sms,
      text: text,
      sender: '85540',
      receivedAt: at,
      alsoReceivedAt: also ?? at,
    );
    final old = now.subtract(const Duration(days: 40));
    bridge
      ..allowed = true
      ..smsAllowed = true
      ..inbox = [
        saved(
          r'Banco: Compraste $12.000 en OXXO con tu T.Deb *5678.',
          now.subtract(const Duration(days: 91)),
        ),
        // Dos compras iguales y seguidas son dos.
        saved(r'Banco: Compraste $3.200 en METRO con tu T.Deb *5678.', old),
        saved(
          r'Banco: Compraste $3.200 en METRO con tu T.Deb *5678.',
          old.add(const Duration(seconds: 20)),
        ),
        saved('Banco: tu clave dinámica es 123456', old),
        // Ya se había detectado al llegar, con la otra hora.
        saved(sms, now.subtract(const Duration(hours: 5)), also: now),
      ];
    await turnOnCapture(db);
    await openSettings(tester);
    await arrive(tester, CaptureSource.sms, sms);
    expect(await count('detected_transactions'), 1);

    final tile = find.byKey(const Key('capture-import'));
    await tapTile(tester, tile);
    expect(find.text(PermissionTexts.smsImport.title), findsOneWidget);
    expect(bridge.inboxAsked, 0);
    await tester.tap(find.text('Ahora no'));
    await settleBackgroundTasks(tester);
    expect(bridge.inboxAsked, 0);
    expect(await count('detected_transactions'), 1);

    await tapTile(tester, tile);
    await tester.tap(find.text('Aceptar y continuar'));
    await settleBackgroundTasks(tester);
    expect(bridge.inboxAsked, 1);
    expect(await count('detected_transactions'), 3);
    expect(find.textContaining('Encontramos 2 movimientos'), findsOneWidget);
    // Sin un aviso por cada uno.
    expect(bridge.notices.length, lessThanOrEqualTo(1));

    // Otra vez no agrega nada.
    await tapTile(tester, tile);
    await tester.tap(find.text('Aceptar y continuar'));
    await settleBackgroundTasks(tester);
    expect(await count('detected_transactions'), 3);
  });

  testWidgets('se eligen apps de bancos, nunca una de mensajes', (
    tester,
  ) async {
    bridge
      ..allowed = true
      ..smsAllowed = true
      ..installed = {'com.nequi.MobileApp'}
      ..messaging = {'com.mi.app.de.mensajes'};
    await turnOnCapture(db);
    await openSettings(tester);
    await tapTile(tester, find.widgetWithText(CheckboxListTile, 'Nequi'));
    expect(
      find.textContaining('una notificación de su propia app'),
      findsOneWidget,
    );
    expect(bridge.banks, {'com.nequi.MobileApp'});

    for (final bad in ['com.mi.app.de.mensajes', 'com.whatsapp']) {
      await tapTile(tester, find.text('Agregar otra app'));
      await tester.enterText(find.byType(TextField), bad);
      await tester.tap(find.text('Agregar'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Es una app de mensajes'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
    }
    expect(bridge.banks, {'com.nequi.MobileApp'});
  });

  testWidgets('una app de mensajes agregada antes sale sola de la lista', (
    tester,
  ) async {
    bridge
      ..allowed = true
      ..smsAllowed = true
      ..messaging = {'com.miapp.sms'};
    await DriftCaptureSettingsRepository(db)
        .setBankApps({'com.miapp.sms', 'com.mibanco.app'});
    await turnOnCapture(db);
    await pumpHome(tester);
    await settleBackgroundTasks(tester);
    expect(bridge.banks, {'com.mibanco.app'});
  });

  testWidgets('si se quita el permiso de SMS, avisa y se puede volver a dar', (
    tester,
  ) async {
    bridge.allowed = true;
    await turnOnCapture(db);
    await openSettings(tester);
    expect(
      find.textContaining('Sin el permiso de SMS no se detectan'),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('capture-missing-permission')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Aceptar y continuar'));
    await settleBackgroundTasks(tester);
    expect(find.text('Falta el permiso'), findsNothing);
  });

  testWidgets('el mismo pago por SMS y por la app del banco es uno solo', (
    tester,
  ) async {
    bridge
      ..allowed = true
      ..smsAllowed = true;
    await DriftCaptureSettingsRepository(db).setBankApps({'com.mibanco.app'});
    await turnOnCapture(db);
    await pumpHome(tester);
    await arrive(tester, CaptureSource.sms, sms);
    await arrive(
      tester,
      CaptureSource.bankApp,
      r'Compra aprobada: Compraste $45.900 en RAPPI con tu tarjeta *5678',
      at: now.add(const Duration(minutes: 3)),
    );
    expect(await count('detected_transactions'), 1);
    // Con otros 4 dígitos, es otro.
    await arrive(
      tester,
      CaptureSource.bankApp,
      r'Compra aprobada: Compraste $45.900 en RAPPI con tu tarjeta *9999',
      at: now.add(const Duration(minutes: 3)),
    );
    expect(await count('detected_transactions'), 2);
  });

  testWidgets('si se quita el permiso, avisa', (tester) async {
    await turnOnCapture(db);
    await pumpHome(tester);
    await openInbox(tester);
    expect(find.textContaining('le falta el permiso'), findsOneWidget);
    expect(find.text('Dar el permiso'), findsOneWidget);
  });

  testWidgets('si el teléfono no la deja arrancar sola, avisa hasta que se '
      'arregle', (tester) async {
    bridge
      ..allowed = true
      ..smsAllowed = true
      ..connected = false
      ..autoStart = false;
    await turnOnCapture(db);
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
      ..smsAllowed = true
      ..connected = false;
    await turnOnCapture(db);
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
    await turnOnCapture(db);
    await pumpHome(tester);
    expect(bridge.reconnections, 0);
    expect(find.textContaining('la detección'), findsNothing);
  });

  testWidgets('el mismo pago por SMS y Google Wallet es uno solo', (
    tester,
  ) async {
    bridge.allowed = true;
    await turnOnCapture(db);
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
    await turnOnCapture(db);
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

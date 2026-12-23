import 'dart:io';

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/capture_bridge.dart';
import 'package:finanzas_app/data/io/phone_permissions.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/domain/privacy/privacy_policy.dart';
import 'package:finanzas_app/features/budgets/presentation/budgets_page.dart';
import 'package:finanzas_app/features/capture/capture_providers.dart';
import 'package:finanzas_app/features/permissions/permission_flow.dart';
import 'package:finanzas_app/features/permissions/permission_texts.dart';
import 'package:finanzas_app/features/permissions/presentation/disclosure_page.dart';
import 'package:finanzas_app/features/permissions/presentation/permission_sheet.dart';
import 'package:finanzas_app/features/permissions/presentation/permissions_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_permissions.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Permisos con explicación (D72).
void main() {
  late AppDatabase db;
  late FakeNotificationScheduler system;
  late FakeCaptureBridge bridge;
  late FakePhonePermissions phone;

  setUp(() {
    db = createTestDatabase();
    system = FakeNotificationScheduler()..allowed = false;
    bridge = FakeCaptureBridge();
    phone = FakePhonePermissions();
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
          ...securityOverrides(phone: phone),
          notificationSchedulerProvider.overrideWithValue(system),
          captureBridgeProvider.overrideWithValue(bridge),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    if (find.byKey(const Key('onboarding-skip')).evaluate().isNotEmpty) {
      await skipOnboarding(tester);
    }
    await settleBackgroundTasks(tester);
  }

  BuildContext home(WidgetTester tester) =>
      tester.element(find.byType(Scaffold).last);

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await settleBackgroundTasks(tester);
  }

  Future<void> openPermissions(WidgetTester tester) async {
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-permissions')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tap(tester, find.byKey(const Key('settings-permissions')));
    expect(find.byType(PermissionsPage), findsOneWidget);
  }

  group('La hoja', () {
    Future<bool?> ask(
      WidgetTester tester,
      Future<void> Function() answer,
    ) async {
      await pumpHome(tester);
      // Alta, para que quede sitio donde tocar afuera de la hoja.
      tester.view.physicalSize = const Size(1080, 4000);
      await tester.pumpAndSettle();
      bool? accepted;
      showPermissionSheet(
        home(tester),
        PermissionTexts.notifications,
      ).then((v) => accepted = v).ignore();
      await tester.pumpAndSettle();
      for (final t in const ['Para qué', 'Qué no hace', 'Si no aceptas']) {
        expect(find.text(t), findsOneWidget);
      }
      // No se cierra sola.
      await tester.pump(const Duration(minutes: 5));
      expect(accepted, isNull);
      await answer();
      await tester.pumpAndSettle();
      return accepted;
    }

    testWidgets('"Continuar" acepta', (tester) async {
      expect(
        await ask(tester, () => tester.tap(find.text('Continuar'))),
        isTrue,
      );
    });

    testWidgets('"Ahora no" no acepta', (tester) async {
      expect(
        await ask(tester, () => tester.tap(find.text('Ahora no'))),
        isFalse,
      );
    });

    testWidgets('tocar afuera no acepta', (tester) async {
      expect(
        await ask(tester, () => tester.tapAt(const Offset(200, 40))),
        isFalse,
      );
    });

    testWidgets('volver atrás no acepta', (tester) async {
      expect(await ask(tester, () => tester.binding.handlePopRoute()), isFalse);
    });

    testWidgets('con la letra más grande, los botones quedan a la vista', (
      tester,
    ) async {
      await pumpHome(tester);
      tester.view.physicalSize = const Size(800, 1400);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      showPermissionSheet(home(tester), PermissionTexts.notifications).ignore();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Ahora no'));
      await tester.pumpAndSettle();
      expect(find.text('Ahora no'), findsNothing);
    });
  });

  group('El aviso destacado', () {
    const all = [
      PermissionTexts.smsAccess,
      PermissionTexts.smsImport,
      PermissionTexts.captureAccess,
      PermissionTexts.driveBackup,
    ];

    Future<bool?> ask(
      WidgetTester tester,
      Disclosure text,
      Future<void> Function() answer,
    ) async {
      bool? accepted;
      showDisclosure(home(tester), text).then((v) => accepted = v).ignore();
      await tester.pumpAndSettle();
      expect(find.text(text.title), findsOneWidget);
      await answer();
      await tester.pumpAndSettle();
      return accepted;
    }

    testWidgets('solo el botón de aceptar cuenta como aceptar', (tester) async {
      await pumpHome(tester);
      for (final text in all) {
        expect(
          await ask(tester, text, () => tester.tap(find.text(text.accept))),
          isTrue,
        );
        expect(
          await ask(tester, text, () => tester.tap(find.text('Ahora no'))),
          isFalse,
        );
        expect(
          await ask(tester, text, () => tester.binding.handlePopRoute()),
          isFalse,
        );
      }
    });

    testWidgets('con la letra más grande, los botones quedan a la vista', (
      tester,
    ) async {
      await pumpHome(tester);
      tester.view.physicalSize = const Size(800, 1400);
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpAndSettle();
      for (final text in all) {
        await ask(tester, text, () => tester.tap(find.text('Ahora no')));
        expect(tester.takeException(), isNull);
      }
    });

    test('dice todo lo que exige Google Play', () {
      for (final text in [
        PermissionTexts.smsAccess,
        PermissionTexts.smsImport,
        PermissionTexts.captureAccess,
      ]) {
        final body = [for (final (t, b) in text.parts) '$t $b'].join(' ');
        for (final said in [
          'banco', 'el valor, la moneda, el comercio, los últimos 4 ', //
          'la fecha', 'Nunca el mensaje completo', 'se queda en tu teléfono',
          'códigos de verificación', 'no son de bancos',
        ]) {
          expect(body, contains(said), reason: text.title);
        }
      }
      expect(
        PermissionTexts.smsAccess.parts.last.$2,
        contains('desactivarlo en cualquier momento'),
      );
    });
  });

  group('Permiso de SMS', () {
    final sms = find.byKey(const Key('permission-sms'));

    testWidgets('abrir la app nunca lo pide', (tester) async {
      await DriftProfileRepository(db).completeOnboarding(displayName: 'Ana');
      await pumpHome(tester);
      expect((bridge.smsAsked, bridge.inboxAsked), (0, 0));
    });

    testWidgets('primero se explica, y con "Ahora no" no se pide', (
      tester,
    ) async {
      await pumpHome(tester);
      await openPermissions(tester);
      await tap(tester, sms);
      expect(find.text(PermissionTexts.smsAccess.title), findsOneWidget);
      expect(bridge.smsAsked, 0);
      await tap(tester, find.text('Ahora no'));
      expect(bridge.smsAsked, 0);
      expect(bridge.sms, isFalse);
    });

    testWidgets('al aceptar se enciende solo lo de SMS', (tester) async {
      await pumpHome(tester);
      await openPermissions(tester);
      await tap(tester, sms);
      await tap(tester, find.text('Aceptar y continuar'));
      expect(bridge.smsAsked, 1);
      expect(bridge.sms, isTrue);
      expect(bridge.wallet, isEmpty);
      expect(
        find.descendant(of: sms, matching: find.text('Permitido')),
        findsOneWidget,
      );
    });

    testWidgets('si el teléfono ya no pregunta, dice cómo activarlo', (
      tester,
    ) async {
      bridge.smsAnswer = PhoneAnswer.blocked;
      await pumpHome(tester);
      await openPermissions(tester);
      await tap(tester, sms);
      await tap(tester, find.text('Aceptar y continuar'));
      expect(find.text(PermissionTexts.smsBlocked.title), findsOneWidget);
      bridge.smsAnswer = PhoneAnswer.granted;
      await tap(tester, find.text('Abrir ajustes'));
      expect(phone.settingsOpened, 1);
      expect(bridge.sms, isTrue);
    });
  });

  group('Notificaciones', () {
    testWidgets('abrir la app nunca las pide', (tester) async {
      await DriftProfileRepository(db).completeOnboarding(displayName: 'Ana');
      await pumpHome(tester);
      expect(system.permissionRequests, 0);
      expect(find.text('¿Quieres que te avisemos?'), findsNothing);
    });

    testWidgets('se ofrecen una sola vez, y decir que no no insiste', (
      tester,
    ) async {
      await pumpHome(tester);
      offerNotifications(home(tester)).ignore();
      await settleBackgroundTasks(tester);
      expect(find.text('¿Quieres que te avisemos?'), findsOneWidget);
      await tap(tester, find.text('Ahora no'));
      expect(system.permissionRequests, 0);

      offerNotifications(home(tester)).ignore();
      await settleBackgroundTasks(tester);
      expect(find.text('¿Quieres que te avisemos?'), findsNothing);
    });

    testWidgets('si ya están bloqueadas, no se ofrecen', (tester) async {
      phone.prompt = NotificationPrompt.none;
      await pumpHome(tester);
      offerNotifications(home(tester)).ignore();
      await settleBackgroundTasks(tester);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('si Android deja preguntar otra vez, pregunta', (tester) async {
      await pumpHome(tester);
      await openPermissions(tester);
      final row = find.byKey(const Key('permission-notifications'));
      system.grants = false;
      await tap(tester, row);
      await tap(tester, find.text('Continuar'));
      expect(system.permissionRequests, 1);

      phone.prompt = NotificationPrompt.again;
      system.grants = true;
      await tap(tester, row);
      expect(find.text('Abrir ajustes'), findsNothing);
      await tap(tester, find.text('Continuar'));
      expect(system.permissionRequests, 2);
      expect(
        find.descendant(of: row, matching: find.text('Permitido')),
        findsOneWidget,
      );
    });

    testWidgets('crear un presupuesto las ofrece', (tester) async {
      await pumpHome(tester);
      showBudgetEditor(home(tester)).ignore();
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '100000');
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Alimentación').last);
      await tester.pumpAndSettle();
      await tap(tester, find.text('Crear presupuesto'));
      expect(find.text('¿Quieres que te avisemos?'), findsOneWidget);
      await tap(tester, find.text('Ahora no'));
      expect(system.permissionRequests, 0);
    });
  });

  group('Pantalla Permisos', () {
    testWidgets('muestra todos y cómo cambiarlos', (tester) async {
      await pumpHome(tester);
      await openPermissions(tester);
      expect(find.text('Sin permitir'), findsNWidgets(3));
      expect(find.text('Sin usar'), findsOneWidget);
      await tap(tester, find.byKey(const Key('permission-phone-settings')));
      expect(phone.settingsOpened, 1);
      for (final note in [
        ...PermissionTexts.automatic.values,
        ...PermissionTexts.unused,
      ]) {
        await tester.scrollUntilVisible(
          find.text(note.title),
          200,
          scrollable: find.byType(Scrollable).last,
        );
      }
    });

    testWidgets('"Ahora no" deja la captura apagada', (tester) async {
      await pumpHome(tester);
      await openPermissions(tester);
      await tap(tester, find.byKey(const Key('permission-capture')));
      await tap(tester, find.text('Ahora no'));
      expect(bridge.opened, 0);
      expect(bridge.wallet, isEmpty);
    });

    testWidgets('con acceso y la captura apagada, lo dice', (tester) async {
      bridge.allowed = true;
      await DriftCaptureSettingsRepository(db).setEnabled(enabled: false);
      await pumpHome(tester);
      await openPermissions(tester);
      expect(find.textContaining('Está apagado en la app'), findsOneWidget);
      await tap(tester, find.byKey(const Key('permission-capture')));
      expect(bridge.opened, 1);
    });
  });

  testWidgets('Autoinicio solo sale en los teléfonos que lo tienen', (
    tester,
  ) async {
    final row = find.byKey(const Key('permission-auto-start'));
    await pumpHome(tester);
    await openPermissions(tester);
    expect(row, findsNothing);

    bridge.autoStart = false;
    ProviderScope.containerOf(tester.element(find.byType(PermissionsPage)))
        .invalidate(capturePermissionProvider);
    await settleBackgroundTasks(tester);
    expect(
      find.descendant(of: row, matching: find.text('Sin permitir')),
      findsOneWidget,
    );
    await tap(tester, row);
    expect(
      find.descendant(of: row, matching: find.text('Permitido')),
      findsOneWidget,
    );
  });

  test('la política explica cada permiso', () {
    final explained = [
      for (final section in PrivacyPolicy.sections)
        for (final block in section.blocks)
          if (block is PolicyList)
            for (final item in block.items) item.title,
    ];
    for (final note in [
      PermissionTexts.notificationsNote,
      PermissionTexts.smsNote,
      PermissionTexts.captureNote,
      PermissionTexts.biometricsNote,
      PermissionTexts.autoStartNote,
      ...PermissionTexts.automatic.values,
    ]) {
      expect(
        explained.any((t) => t?.startsWith(note.title) ?? false),
        isTrue,
        reason: note.title,
      );
    }
  });

  test('los permisos de la app están explicados, y no pide otros', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    final declared = {
      for (final m in RegExp(
        r'<uses-permission\s+android:name="android\.permission\.(\w+)"'
        r'(\s+tools:node="remove")?',
      ).allMatches(manifest))
        if (m[2] == null) m[1]!,
    };
    // Del grupo SMS, solo estos dos (D76). Tienen su propio aviso.
    final sms = {
      for (final p in declared)
        if (p.contains(RegExp('SMS|MMS|WAP'))) p,
    };
    expect(sms, {'RECEIVE_SMS', 'READ_SMS'});
    declared.removeAll(sms);
    // La cámara se pide al usarla, con su explicación (D102).
    expect(declared.remove('CAMERA'), isTrue);
    expect(PermissionTexts.cameraNote.title, 'Cámara');
    expect(declared, isNotEmpty);
    expect(PermissionTexts.automatic.keys, containsAll(declared));
    expect(manifest, isNot(contains('EXACT_ALARM"')));
  });
}

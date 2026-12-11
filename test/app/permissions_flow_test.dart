import 'dart:io';

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/phone_permissions.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/domain/privacy/privacy_policy.dart';
import 'package:finanzas_app/features/budgets/presentation/budgets_page.dart';
import 'package:finanzas_app/features/capture/capture_providers.dart';
import 'package:finanzas_app/features/permissions/permission_flow.dart';
import 'package:finanzas_app/features/permissions/permission_texts.dart';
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
        PermissionTexts.captureAccess,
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
      showPermissionSheet(home(tester), PermissionTexts.captureAccess).ignore();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Ahora no'));
      await tester.pumpAndSettle();
      expect(find.text('Ahora no'), findsNothing);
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
      expect(find.text('Sin permitir'), findsNWidgets(2));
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
      expect(bridge.sms, isEmpty);
    });

    testWidgets('con acceso y la captura apagada, lo dice', (tester) async {
      bridge.allowed = true;
      await DriftCaptureSettingsRepository(db).setEnabled(enabled: false);
      await pumpHome(tester);
      await openPermissions(tester);
      expect(find.textContaining('La captura está apagada'), findsOneWidget);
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
    ProviderScope.containerOf(
      tester.element(find.byType(PermissionsPage)),
    ).invalidate(capturePermissionProvider);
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
      PermissionTexts.captureNote,
      PermissionTexts.biometricsNote,
      PermissionTexts.autoStartNote,
      ...PermissionTexts.automatic.values,
    ]) {
      expect(explained, contains(note.title));
    }
  });

  test('los permisos de la app están explicados, y no pide otros', () {
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    final declared = [
      for (final m in RegExp(
        r'<uses-permission\s+android:name="android\.permission\.(\w+)"',
      ).allMatches(manifest))
        m[1]!,
    ];
    expect(declared, isNotEmpty);
    expect(PermissionTexts.automatic.keys, containsAll(declared));
    expect(manifest, isNot(contains('EXACT_ALARM"')));
  });
}

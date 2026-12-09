import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/table_file.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late MemorySecureStore store;

  setUp(() {
    db = createTestDatabase();
    store = MemorySecureStore();
  });
  tearDown(() => db.close());

  final next = find.byKey(const Key('onboarding-next'));
  final back = find.byKey(const Key('onboarding-back'));

  Future<void> pumpApp(
    WidgetTester tester, {
    Size size = const Size(1080, 2400),
  }) async {
    // Pantalla de teléfono, como el resto de pruebas de la app.
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(store: store),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  const titles = [
    '¡Bienvenido a Hoymoni!',
    'Inicia con tu cuenta de Google',
    'Elige y modifica tu avatar',
    'Controla tu dinero',
    'Registra tus movimientos',
    'No olvides tus pagos',
    'Organiza y analiza tus gastos',
    'Importa tus datos desde Excel',
    'Copia de seguridad y funciona sin Internet',
    'Mantén tu información siempre segura',
  ];

  testWidgets('los 10 pasos en orden, con Atrás y el gesto de volver', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text(titles.first), findsOneWidget);
    expect(find.text('Comenzar'), findsOneWidget);
    expect(back, findsNothing);
    expect(find.bySemanticsLabel('Paso 1 de 10'), findsOneWidget);

    for (var i = 1; i < titles.length; i++) {
      await tap(tester, next);
      expect(find.text(titles[i]), findsOneWidget, reason: titles[i]);
      expect(find.bySemanticsLabel('Paso ${i + 1} de 10'), findsOneWidget);
    }
    // Último paso: decidir el PIN, sin "Siguiente" ni "Omitir".
    expect(next, findsNothing);
    expect(onboardingSkip, findsNothing);
    expect(find.text('Crear un PIN'), findsOneWidget);
    expect(find.text('Continuar sin PIN'), findsOneWidget);

    // El gesto de volver retrocede un paso (no cierra la app).
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text(titles[8]), findsOneWidget);
    await tap(tester, back);
    expect(find.text(titles[7]), findsOneWidget);
  });

  testWidgets('"Omitir" lleva al PIN; "Continuar sin PIN" entra a la app', (
    tester,
  ) async {
    await pumpApp(tester);
    await tap(tester, onboardingSkip);
    expect(find.text(titles.last), findsOneWidget);
    await tap(tester, find.byKey(const Key('onboarding-no-pin')));

    expect(find.text('Hola'), findsOneWidget);
    expect(find.byType(FloatingNavBar), findsOneWidget);
    expect(store.values.containsKey('pin_hash'), isFalse);
  });

  testWidgets('"Crear un PIN" usa el mismo PIN de Ajustes › Seguridad', (
    tester,
  ) async {
    await pumpApp(tester);
    await tap(tester, onboardingSkip);
    await tap(tester, find.byKey(const Key('onboarding-create-pin')));
    Future<void> typePin(String pin) async {
      for (final digit in pin.split('')) {
        await tester.tap(find.byKey(Key('pin-key-$digit')));
        await tester.pump();
      }
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();
    }

    await typePin('2580');
    await tap(tester, find.byKey(const Key('pin-continue')));
    expect(find.text('Repite el PIN'), findsOneWidget);
    await typePin('2580');
    for (var i = 0; i < 20 && find.text('Hola').evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('Hola'), findsOneWidget);
    expect(store.values['pin_hash'], isNotNull);
    expect(store.values['pin_hash'], isNot(contains('2580')));
  });

  testWidgets('el paso de Excel muestra solo los formatos que se importan', (
    tester,
  ) async {
    await pumpApp(tester);
    for (var i = 0; i < 7; i++) {
      await tap(tester, next);
    }
    expect(find.text(titles[7]), findsOneWidget);
    for (final format in TableFile.formats) {
      expect(find.text(format), findsOneWidget);
    }
    // .xls no se puede leer: no se promete.
    expect(find.text('XLS'), findsNothing);
  });

  testWidgets('en un teléfono pequeño ningún paso se desborda', (tester) async {
    await pumpApp(tester, size: const Size(720, 1280)); // 288 × 512 dp
    for (var i = 1; i < titles.length; i++) {
      expect(tester.takeException(), isNull);
      await tap(tester, next);
    }
    expect(tester.takeException(), isNull);
    expect(find.text(titles.last), findsOneWidget);
  });

  testWidgets('las 4 pestañas navegan', (tester) async {
    await pumpApp(tester);
    await skipOnboarding(tester);

    await tester.tap(find.text('Movimientos'));
    await tester.pumpAndSettle();
    expect(find.text('Sin movimientos'), findsOneWidget);

    await tester.tap(find.text('Datos'));
    await tester.pumpAndSettle();
    expect(find.text('Tabla vacía'), findsOneWidget);

    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    expect(find.text('Categorías'), findsOneWidget);
  });
}

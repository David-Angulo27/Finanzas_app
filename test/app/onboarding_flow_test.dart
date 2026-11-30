import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  Future<void> pumpApp(WidgetTester tester) async {
    // Pantalla de teléfono, como el resto de pruebas de la app.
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
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('primer inicio muestra la bienvenida', (tester) async {
    await pumpApp(tester);
    expect(find.text('Bienvenido a Hoymoni'), findsOneWidget);
    expect(find.text('Omitir por ahora'), findsOneWidget);
  });

  testWidgets('"Omitir por ahora" entra a la app sin obligar a configurar', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.text('Omitir por ahora'));
    await tester.pumpAndSettle();

    expect(find.text('Hola'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('el nombre de la configuración aparece en el inicio', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.enterText(find.byType(TextField), 'David');
    await tester.tap(find.text('Empezar'));
    await tester.pumpAndSettle();

    expect(find.text('Hola, David'), findsOneWidget);
  });

  testWidgets('las 4 pestañas navegan', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Omitir por ahora'));
    await tester.pumpAndSettle();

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

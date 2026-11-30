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
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Omitir por ahora'));
    await tester.pumpAndSettle();
  }

  testWidgets('registrar "Café \$8.000" en pocos pasos actualiza el inicio', (
    tester,
  ) async {
    await pumpHome(tester);
    expect(find.text('Dinero disponible'), findsOneWidget);
    expect(find.text('Efectivo'), findsWidgets);

    // 1. Botón Registrar → 2. importe → 3. descripción → 4. categoría → Guardar.
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '8000');
    await tester.enterText(find.byKey(const Key('description')), 'Café');
    await tester.tap(find.text('🍽️ Alimentación'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // El saldo se deriva del movimiento: Efectivo y el disponible quedan en −8.000.
    expect(find.text(r'-$8.000'), findsWidgets);
    expect(find.text('Café'), findsOneWidget);
  });

  testWidgets('el registro rápido rechaza un importe vacío sin cerrar', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe un importe válido.'), findsOneWidget);
  });

  testWidgets('editar el importe desde la lista recalcula el saldo', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '50000');
    await tester.tap(find.text('🍽️ Alimentación'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // Toca el movimiento en "Últimos movimientos" y corrige el importe.
    await tester.ensureVisible(find.text('Alimentación').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alimentación').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '45000');
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();

    expect(find.text(r'-$45.000'), findsWidgets);
    expect(find.text(r'-$50.000'), findsNothing);
  });
}

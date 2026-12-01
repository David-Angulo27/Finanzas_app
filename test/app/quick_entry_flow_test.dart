import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/features/transactions/presentation/transaction_tile.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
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
    // Las cuentas quedan bajo los accesos rápidos: se desplaza hasta ellas.
    await tester.scrollUntilVisible(
      find.text('Cuentas'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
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
    await showOnHome(tester, find.text('Café'));
    expect(find.text('Café'), findsOneWidget);
  });

  testWidgets('inicio de Hoymoni: dona del mes, ocultar saldo y acceso '
      'rápido de ingreso', (tester) async {
    await pumpHome(tester);
    expect(find.text('Aún no hay gastos este mes'), findsOneWidget);

    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '8000');
    await tester.tap(find.text('🍽️ Alimentación'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // La dona muestra el gasto del mes y su reparto en texto.
    expect(find.byKey(const Key('home-donut')), findsOneWidget);
    expect(find.text('Alimentación'), findsWidgets);
    expect(find.text('100 %'), findsOneWidget);

    // El ojo oculta las cifras de la tarjeta del saldo y las vuelve a mostrar.
    await tester.tap(find.byKey(const Key('hero-eye')));
    await tester.pumpAndSettle();
    expect(find.text('••••••'), findsOneWidget);
    await tester.tap(find.byKey(const Key('hero-eye')));
    await tester.pumpAndSettle();
    expect(find.text('••••••'), findsNothing);

    // "Ingreso" abre el registro ya como ingreso: el saldo sube.
    await tester.tap(find.byKey(const Key('quick-income')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '20000');
    // Solo aparecen categorías de ingreso: el registro abrió como ingreso.
    expect(find.text('🍽️ Alimentación'), findsNothing);
    await tester.tap(find.text('💼 Trabajo'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text(r'$12.000'), findsWidgets); // −8.000 + 20.000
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
    // (La dona del mes también dice "Alimentación": se busca en la fila.)
    final row = find.descendant(
      of: find.byType(TransactionTile),
      matching: find.text('Alimentación'),
    );
    await showOnHome(tester, row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '45000');
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();

    expect(find.text(r'-$45.000'), findsWidgets);
    expect(find.text(r'-$50.000'), findsNothing);
  });
}

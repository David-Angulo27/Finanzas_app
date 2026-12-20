import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/features/home/presentation/home_page.dart';
import 'package:finanzas_app/features/transactions/presentation/transaction_tile.dart';
import 'package:finanzas_app/shared/widgets/money_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/emoji_finder.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
    await fundCash(db);
  });
  tearDown(() => db.close());

  Future<void> pumpHome(
    WidgetTester tester, {
    MemorySecureStore? store,
    bool firstRun = true,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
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
    if (firstRun) await skipOnboarding(tester);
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
    await tester.tap(findEmojiText('🍽️ Alimentación'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // El saldo se deriva del movimiento: Efectivo y el disponible pasan de
    // 100.000 a 92.000.
    expect(find.text(r'$92.000'), findsWidgets);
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
    await tester.tap(findEmojiText('🍽️ Alimentación'));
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
    expect(findEmojiText('🍽️ Alimentación'), findsNothing);
    await tester.tap(findEmojiText('💼 Trabajo'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text(r'$112.000'), findsWidgets); // 92.000 + 20.000
  });

  testWidgets('elegir la fecha no vuelve a abrir el teclado', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byKey(const Key('amount')));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    final date = find.byIcon(Icons.calendar_today_outlined).last;
    await tester.ensureVisible(date);
    await tester.pumpAndSettle();
    await tester.tap(date);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(
      find
          .descendant(
            of: find.byType(DatePickerDialog),
            matching: find.byType(TextButton),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('el saldo oculto sigue oculto al desplazarse y al reabrir', (
    tester,
  ) async {
    final store = MemorySecureStore();
    await pumpHome(tester, store: store);
    await tester.tap(find.byKey(const Key('hero-eye')));
    await tester.pumpAndSettle();
    expect(find.text('••••••'), findsOneWidget);

    // Se baja hasta las cuentas (la tarjeta del saldo sale de la lista y se
    // destruye) y se vuelve arriba: las cifras siguen ocultas.
    await showOnHome(tester, find.text('Cuentas'));
    // Los saldos de las cuentas también quedan ocultos.
    final cash = find.widgetWithText(ListTile, 'Efectivo').first;
    expect(
      find.descendant(of: cash, matching: find.text('••••')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: cash, matching: find.byType(MoneyText)),
      findsNothing,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('hero-eye')),
      -200,
      scrollable: find
          .descendant(
            of: find.byType(HomePage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.text('••••••'), findsOneWidget);
    expect(store.values['hide_amounts'], 'true');

    // Al reabrir la app (otro ProviderScope con el mismo almacén) también.
    await tester.pumpWidget(const SizedBox());
    await pumpHome(tester, store: store, firstRun: false);
    expect(find.text('••••••'), findsOneWidget);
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

  testWidgets('sin saldo suficiente avisa y no cierra ni registra', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '150000');
    await tester.tap(findEmojiText('🍽️ Alimentación'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Saldo insuficiente en "Efectivo"'),
      findsOneWidget,
    );

    // Se corrige ahí mismo y se guarda.
    await tester.enterText(find.byKey(const Key('amount')), '100000');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Saldo insuficiente'), findsNothing);
    expect(find.text(r'$0'), findsWidgets);
  });

  testWidgets('editar el importe desde la lista recalcula el saldo', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '50000');
    await tester.tap(findEmojiText('🍽️ Alimentación'));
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

    // 100.000 − 45.000, ya no − 50.000.
    expect(find.text(r'$55.000'), findsWidgets);
    expect(find.text(r'$50.000'), findsNothing);
  });
}

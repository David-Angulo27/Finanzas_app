import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/domain/ledger/gmf.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/emoji_finder.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

/// El cuatro por mil en el formulario (D106): apagado por defecto, calculado
/// al 0,4 % y corregible.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
    await fundCash(db);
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
          ...securityOverrides(),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
  }

  /// Desliza el formulario hacia abajo, como lo haría la persona, hasta que
  /// [finder] quede a la vista.
  Future<void> show(WidgetTester tester, Finder finder) async {
    final sheet = find
        .ancestor(
          of: find.byKey(const Key('amount')),
          matching: find.byType(Scrollable),
        )
        .first;
    final view = tester.getRect(sheet);
    for (var i = 0; i < 6 && tester.getRect(finder).bottom > view.bottom; i++) {
      await tester.drag(sheet, const Offset(0, -200));
      await tester.pumpAndSettle();
    }
  }

  Future<int?> storedGmf() async =>
      (await db.customSelect('SELECT gmf_amount FROM transactions').getSingle())
          .readNullable<int>('gmf_amount');

  testWidgets('viene apagado: si no se toca, el gasto queda como siempre', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '8000');
    final toggle = find.byKey(const Key('gmf-switch'));
    await show(tester, toggle);
    expect(tester.widget<SwitchListTile>(toggle).value, isFalse);
    expect(find.byKey(const Key('gmf-amount')), findsNothing);

    await tester.tap(findEmojiText('🍽️ Alimentación'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text(r'$92.000'), findsWidgets);
    expect(await storedGmf(), isNull);
  });

  testWidgets('encendido calcula el 0,4 %, se puede corregir y se descuenta', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '50000');
    final toggle = find.byKey(const Key('gmf-switch'));
    await show(tester, toggle);
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    final field = find.byKey(const Key('gmf-amount'));
    expect(tester.widget<TextField>(field).controller!.text, '200');
    expect(find.text(r'$50.000'), findsWidgets);
    expect(
      tester.widget<Text>(find.byKey(const Key('gmf-total'))).data,
      r'$50.200',
    );

    // Cambia el importe: el calculado se calcula de nuevo.
    await tester.enterText(find.byKey(const Key('amount')), '60000');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '240');

    // El banco cobró otro valor: se respeta aunque cambie el importe.
    await show(tester, field);
    await tester.enterText(field, '300');
    await tester.enterText(find.byKey(const Key('amount')), '50000');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(field).controller!.text, '300');
    expect(
      tester.widget<Text>(find.byKey(const Key('gmf-total'))).data,
      r'$50.300',
    );

    await tester.ensureVisible(findEmojiText('🍽️ Alimentación'));
    await tester.tap(findEmojiText('🍽️ Alimentación'));
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // 100.000 − 50.000 − 300.
    expect(find.text(r'$49.700'), findsWidgets);
    expect(await storedGmf(), 30000);
    // El movimiento, con su 4×1.000, en los recientes de Inicio.
    final row = find.textContaining('Con \$300 de ${Gmf.label}');
    await showOnHome(tester, row);
    expect(row, findsOneWidget);
  });
}

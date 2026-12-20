import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/emoji_finder.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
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
    await skipOnboarding(tester);
  }

  testWidgets('crear una categoría propia desde el registro, con un emoji '
      'escrito, y usarla de una vez', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '30000');

    await tester.tap(find.byKey(const Key('new-category')));
    await tester.pumpAndSettle();
    // Desde un gasto, la categoría nueva es de gasto: no se ofrece cambiarla.
    expect(find.byType(SegmentedButton<CategoryKind>), findsNothing);
    await tester.enterText(find.byKey(const Key('category-name')), 'Mascotas');
    await tester.enterText(find.byKey(const Key('category-emoji')), '🦜');
    await tester.tap(find.text('Crear').last);
    await settleBackgroundTasks(tester);

    // Volvió al registro con la categoría nueva ya elegida.
    final chip = tester.widget<ChoiceChip>(
      find.widgetWithText(ChoiceChip, '🦜 Mascotas'),
    );
    expect(chip.selected, isTrue);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);

    final saved = await tester.runAsync(
      () => db.select(db.categoryTable).get(),
    );
    final mascotas = saved!.singleWhere((c) => c.name == 'Mascotas');
    expect(mascotas.emoji, '🦜');
    expect(mascotas.kind, CategoryKind.expense);
    // Las predeterminadas siguen ahí.
    expect(saved.map((c) => c.name), contains('Alimentación'));
  });

  testWidgets('un emoji inválido se explica sin cerrar el panel', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-category')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('category-name')), 'Viajes');
    await tester.enterText(find.byKey(const Key('category-emoji')), '🍕🍔');
    await tester.tap(find.text('Crear').last);
    await settleBackgroundTasks(tester);
    expect(find.text('El ícono debe ser un solo emoji.'), findsOneWidget);
  });

  testWidgets('"Cuota de manejo" no se puede renombrar desde Ajustes', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categorías'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text(DefaultCategories.cardFee),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text(DefaultCategories.cardFee));
    await tester.pumpAndSettle();

    final name = tester.widget<TextField>(
      find.byKey(const Key('category-name')),
    );
    expect(name.enabled, isFalse);
    expect(find.textContaining('solo se puede cambiar el ícono'), findsOne);
  });

  testWidgets('Inicio abre la misma pantalla de Categorías de Ajustes, sin '
      'cambiar de pestaña, y lo creado allí se ve en Ajustes', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('quick-categories')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Categorías'), findsOneWidget);
    // Sigue en la pestaña Inicio.
    final bar = tester.widget<FloatingNavBar>(find.byType(FloatingNavBar));
    expect(bar.selectedIndex, 0);

    await tester.tap(find.text('Nueva'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('category-name')), 'Mascotas');
    await tester.enterText(find.byKey(const Key('category-emoji')), '🦜');
    await tester.tap(find.text('Crear').last);
    await settleBackgroundTasks(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categorías'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Mascotas'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Mascotas'), findsOneWidget);
  });

  testWidgets('desde Inicio > Recurrentes se crea una categoría en el editor '
      'y queda elegida', (tester) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('quick-recurring')));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(AppBar, 'Recurrentes'), findsOneWidget);
    await tester.tap(find.text('Nuevo recurrente'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('new-category')));
    await tester.tap(find.byKey(const Key('new-category')));
    await tester.pumpAndSettle();
    expect(find.byType(SegmentedButton<CategoryKind>), findsNothing);
    await tester.enterText(find.byKey(const Key('category-name')), 'Gimnasio');
    await tester.enterText(find.byKey(const Key('category-emoji')), '🏋️');
    await tester.tap(find.text('Crear').last);
    await settleBackgroundTasks(tester);

    final chip = tester.widget<ChoiceChip>(
      find.ancestor(
        of: findEmojiText('🏋️ Gimnasio'),
        matching: find.byType(ChoiceChip),
      ),
    );
    expect(chip.selected, isTrue);
  });

  testWidgets('elegir un dibujo de la lista guarda su emoji de siempre', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-category')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('category-name')), 'Pizzas');
    final pizza = find.byTooltip('Comida rápida');
    await tester.ensureVisible(pizza);
    await tester.pumpAndSettle();
    await tester.tap(pizza);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Crear').last);
    await tester.tap(find.text('Crear').last);
    await settleBackgroundTasks(tester);

    expect(findEmojiText('🍕 Pizzas'), findsOneWidget);
  });
}

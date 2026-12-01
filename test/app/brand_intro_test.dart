import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/features/security/presentation/brand_intro.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int finished;

  setUp(() => finished = 0);

  Future<void> pumpIntro(WidgetTester tester, {required bool ready}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: BrandIntro(ready: ready, onFinished: () => finished++),
        ),
      );

  testWidgets('escribe "Hoymoni" letra por letra y se anuncia como Hoymoni', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpIntro(tester, ready: false);
    await tester.pump(BrandIntro.revealDuration);

    final letters = tester
        .widgetList<Text>(find.byType(Text))
        .map((t) => t.data)
        .join();
    expect(letters, 'Hoymoni');
    expect(find.bySemanticsLabel('Hoymoni'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('si la app no está lista, el logo espera sin terminar', (
    tester,
  ) async {
    await pumpIntro(tester, ready: false);
    await tester.pump(BrandIntro.revealDuration);
    await tester.pump(const Duration(seconds: 5));
    expect(finished, 0);
    expect(find.text('H'), findsOneWidget);

    // Lista: se desvanece y avisa una sola vez.
    await pumpIntro(tester, ready: true);
    await tester.pumpAndSettle();
    expect(finished, 1);
  });

  testWidgets('con la app lista termina al acabar su movimiento, sin pausa '
      'extra', (tester) async {
    await pumpIntro(tester, ready: true);
    await tester.pump(BrandIntro.revealDuration);
    expect(finished, 0);
    // Solo falta el desvanecimiento (con margen de unos cuadros).
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(finished, 1);
  });

  testWidgets('un toque la salta', (tester) async {
    await pumpIntro(tester, ready: true);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byType(BrandIntro));
    // Termina en lo que dura el desvanecimiento (con margen de unos cuadros),
    // mucho antes de lo que faltaba del movimiento.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(finished, 1);
  });
}

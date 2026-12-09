import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/features/security/presentation/brand_intro.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late int finished;
  late int leaving;

  setUp(() => finished = leaving = 0);

  Future<void> pumpIntro(
    WidgetTester tester, {
    required bool ready,
    bool still = false,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: child!,
      ),
      home: BrandIntro(
        ready: ready,
        onLeaving: () => leaving++,
        onFinished: () => finished++,
      ),
    ),
  );

  Future<void> pumpFor(WidgetTester tester, int milliseconds) async {
    for (var t = 0; t < milliseconds; t += 16) {
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  double progress(WidgetTester tester) =>
      tester.widget<RawLottie>(find.byType(RawLottie)).progress;

  testWidgets('reproduce la animación y se anuncia como Hoymoni', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpIntro(tester, ready: false);
    await pumpFor(tester, 1000);

    expect(progress(tester), inInclusiveRange(0.3, 0.6));
    expect(find.bySemanticsLabel('Hoymoni'), findsOneWidget);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('si la app no está lista, el logo espera sin terminar ni '
      'repetirse', (tester) async {
    await pumpIntro(tester, ready: false);
    await pumpFor(tester, 5000);
    expect(progress(tester), 1);
    expect(leaving, 0);
    expect(finished, 0);

    // Lista: se desvanece y avisa una sola vez.
    await pumpIntro(tester, ready: true);
    await tester.pumpAndSettle();
    expect(leaving, 1);
    expect(finished, 1);
  });

  testWidgets('con la app lista sale en cuanto el logo está completo', (
    tester,
  ) async {
    await pumpIntro(tester, ready: true);
    // Cuadro 118 de 60 por segundo: 1,97 s.
    await pumpFor(tester, 1800);
    expect(leaving, 0);
    await pumpFor(tester, 300);
    expect(leaving, 1);
    await pumpFor(tester, 250);
    expect(finished, 1);
  });

  testWidgets('un toque la salta', (tester) async {
    await pumpIntro(tester, ready: true);
    await pumpFor(tester, 100);
    await tester.tap(find.byType(BrandIntro));
    await pumpFor(tester, 320);
    expect(leaving, 1);
    expect(finished, 1);
  });

  testWidgets('con "quitar animaciones" muestra el logo ya armado', (
    tester,
  ) async {
    await pumpIntro(tester, ready: false, still: true);
    await pumpFor(tester, 100);
    expect(progress(tester), 1);

    await pumpIntro(tester, ready: true, still: true);
    await pumpFor(tester, 320);
    expect(finished, 1);
  });

  test('la animación cubre el ancho y el nombre siempre cabe', () {
    for (final width in [320.0, 360.0, 393.0, 430.0, 600.0, 1280.0]) {
      final scale = BrandIntro.scaleFor(width);
      expect(1080 * scale, greaterThanOrEqualTo(width - 0.001));
      expect(870 * scale, lessThan(width), reason: '$width');
    }
    // En un teléfono normal la moneda mide lo mismo que en el arranque.
    expect(380 * BrandIntro.scaleFor(393), closeTo(149, 0.1));
  });
}

import 'dart:async';
import 'dart:typed_data';

import 'package:finanzas_app/app/theme/app_shapes.dart';
import 'package:finanzas_app/app/theme/report_chart_colors.dart';
import 'package:finanzas_app/shared/widgets/cached_shadow.dart';
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, debugDisableShadows;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Sombra de las tarjetas de Informes dibujada como imagen: debe verse igual
/// que el `BoxShadow` de siempre.
void main() {
  final shadows = ReportChartColors.light.cardShadow;
  const radius = AppRadii.card;

  test('la fila y la columna del medio se pueden estirar', () {
    final b = shadowBitmap(shadows, radius, 1.5);
    expect(b.width, b.height);
    int alpha(int x, int y) => b.pixels[(y * b.width + x) * 4 + 3];
    final half = b.width ~/ 2;
    for (var i = 0; i < b.width; i++) {
      // Junto al centro, todas las filas (y columnas) son iguales.
      for (final d in const [-3, 3]) {
        expect(
          (alpha(i, half) - alpha(i, half + d)).abs(),
          lessThanOrEqualTo(1),
        );
        expect(
          (alpha(half, i) - alpha(half + d, i)).abs(),
          lessThanOrEqualTo(1),
        );
      }
    }
    // Afuera no llega nada, y nunca pasa de las dos sombras juntas.
    expect(alpha(0, 0), 0);
    expect(alpha(b.width - 1, b.height - 1), 0);
    final most = [for (var i = 3; i < b.pixels.length; i += 4) b.pixels[i]]
        .reduce((a, c) => a > c ? a : c);
    expect(most, lessThanOrEqualTo(0x12 + 0x0A));
    expect(most, greaterThan(0x0A));
  });

  test('una tarjeta bajita tiene su imagen a su medida', () {
    final tall = shadowBitmap(shadows, radius, 1.5);
    final short = shadowBitmap(shadows, radius, 1.5, height: 100);
    expect(short.width, tall.width);
    expect(short.height, 100 + 2 * short.margin);
  });

  group('se ve como el BoxShadow', () {
    final key = GlobalKey();

    Future<Uint8List> shot(WidgetTester tester, Widget card) async {
      // En las pruebas, Flutter dibuja las sombras sin difuminar: aquí hace
      // falta el difuminado de verdad para comparar.
      debugDisableShadows = false;
      addTearDown(() => debugDisableShadows = true);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: RepaintBoundary(
              key: key,
              child: ColoredBox(
                color: const Color(0xFFFFFFFF),
                child: Padding(padding: const EdgeInsets.all(60), child: card),
              ),
            ),
          ),
        ),
      );
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final pixels = (await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List();
      }))!;
      debugDisableShadows = true;
      return pixels;
    }

    Widget box(Size size, {List<BoxShadow>? shadows}) => Container(
      width: size.width,
      height: size.height,
      decoration: BoxDecoration(
        color: const Color(0xFFFFFFFF),
        borderRadius: BorderRadius.circular(radius),
        boxShadow: shadows,
      ),
    );

    Widget cached(Size size) =>
        CachedShadow(shadows: shadows, radius: radius, child: box(size));

    /// La imagen de una tarjeta de [size], ya calculada (en la app se calcula
    /// la primera vez que se pinta).
    Future<ShadowSheet?> warm(WidgetTester tester, Size size) async {
      final scale = ShadowSheet.scaleFor(tester.view.devicePixelRatio);
      ShadowSheet? find() =>
          ShadowSheet.lookup(shadows, radius, scale, size, onReady: () {});
      return tester.runAsync<ShadowSheet?>(() async {
        final ready = Completer<void>();
        final sheet = ShadowSheet.lookup(
          shadows,
          radius,
          scale,
          size,
          onReady: ready.complete,
        );
        if (sheet != null) return sheet;
        // Muy angosta: no hay imagen y nunca avisa.
        await ready.future.timeout(
          const Duration(seconds: 2),
          onTimeout: () {},
        );
        return find();
      });
    }

    int worst(Uint8List a, Uint8List b) {
      expect(a.length, b.length);
      var most = 0;
      for (var i = 0; i < a.length; i++) {
        final d = (a[i] - b[i]).abs();
        if (d > most) most = d;
      }
      return most;
    }

    for (final size in const [Size(320, 240), Size(240, 600), Size(300, 80)]) {
      testWidgets('tarjeta de $size', (tester) async {
        expect(await warm(tester, size), isNotNull);
        final expected = await shot(tester, box(size, shadows: shadows));
        final actual = await shot(tester, cached(size));
        // Una sombra del 7 %: una diferencia de 3 de 255 no se ve.
        expect(worst(expected, actual), lessThanOrEqualTo(3));
      });
    }

    testWidgets('una tarjeta muy angosta usa el BoxShadow tal cual', (
      tester,
    ) async {
      const size = Size(90, 300);
      expect(await warm(tester, size), isNull);
      expect(
        worst(
          await shot(tester, box(size, shadows: shadows)),
          await shot(tester, cached(size)),
        ),
        0,
      );
    });

    testWidgets('sin sombras (modo oscuro) no dibuja nada', (tester) async {
      await tester.pumpWidget(
        const Directionality(
          textDirection: TextDirection.ltr,
          child: CachedShadow(shadows: [], radius: radius, child: SizedBox()),
        ),
      );
      expect(ReportChartColors.dark.cardShadow, isEmpty);
      expect(tester.takeException(), isNull);
    });
  });

  test('la imagen se calcula una sola vez', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final a = ShadowSheet.load(shadows, radius, 2);
    final b = ShadowSheet.load(shadows, radius, 2);
    expect(identical(a, b), isTrue);
    final sheet = await a;
    final (:margin, :core) = shadowMeasures(shadows, radius, 2);
    expect(sheet.image.width, core + 2 * margin);
    // Una tarjeta grande usa esa misma imagen, ya lista.
    expect(
      ShadowSheet.lookup(
        shadows,
        radius,
        2,
        Size(core.toDouble(), core * 2.0),
        onReady: () {},
      ),
      same(sheet),
    );
  });
}

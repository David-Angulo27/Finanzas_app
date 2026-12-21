import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Sombras de una tarjeta redondeada, dibujadas como imagen.
///
/// Un `BoxShadow` se difumina de nuevo en cada cuadro, y en Informes, con
/// varias tarjetas a la vez, era lo que más costaba al deslizar. Aquí el
/// difuminado se calcula una sola vez, fuera del hilo de la pantalla, y cada
/// tarjeta lo dibuja estirado como una imagen de nueve partes: las esquinas
/// tal cual y los bordes alargados, que a lo largo son iguales. Una tarjeta
/// bajita, que no da para estirar, tiene su propia imagen a su medida.
///
/// Se ve igual. Mientras la imagen no está lista, o en una tarjeta muy
/// angosta, se dibuja el `BoxShadow` de siempre.
class CachedShadow extends StatefulWidget {
  const CachedShadow({
    required this.shadows,
    required this.radius,
    required this.child,
    super.key,
  });

  /// Las mismas sombras que irían en un `BoxDecoration`.
  final List<BoxShadow> shadows;

  /// Radio de las esquinas de la tarjeta.
  final double radius;

  final Widget child;

  @override
  State<CachedShadow> createState() => _CachedShadowState();
}

class _CachedShadowState extends State<CachedShadow> {
  /// Avisa al pintor cuando su imagen ya está lista.
  final _ready = ValueNotifier(0);

  void _bump() {
    if (mounted) _ready.value++;
  }

  @override
  void dispose() {
    _ready.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ShadowPainter(
      widget.shadows,
      widget.radius,
      ShadowSheet.scaleFor(MediaQuery.devicePixelRatioOf(context)),
      _ready,
      _bump,
    ),
    child: widget.child,
  );
}

class _ShadowPainter extends CustomPainter {
  _ShadowPainter(
    this.shadows,
    this.radius,
    this.scale,
    Listenable ready,
    this.onReady,
  ) : super(repaint: ready);

  final List<BoxShadow> shadows;
  final double radius;
  final double scale;
  final VoidCallback onReady;

  @override
  void paint(Canvas canvas, Size size) {
    if (shadows.isEmpty) return;
    final sheet = ShadowSheet.lookup(
      shadows,
      radius,
      scale,
      size,
      onReady: onReady,
    );
    if (sheet != null) {
      sheet.paint(canvas, size);
      return;
    }
    // Lo mismo que hace un BoxDecoration con estas sombras.
    final rect = Offset.zero & size;
    for (final shadow in shadows) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          rect.shift(shadow.offset).inflate(shadow.spreadRadius),
          Radius.circular(radius),
        ),
        shadow.toPaint(),
      );
    }
  }

  @override
  bool shouldRepaint(_ShadowPainter old) =>
      old.scale != scale ||
      old.radius != radius ||
      !listEquals(old.shadows, shadows);
}

/// La imagen ya difuminada de unas sombras, lista para estirar.
@immutable
class ShadowSheet {
  const ShadowSheet._(this.image, this.scale, this.margin);

  final ui.Image image;

  /// Píxeles de la imagen por unidad de la pantalla.
  final double scale;

  /// Píxeles entre el borde de la imagen y la tarjeta.
  final int margin;

  /// La mitad de la resolución del teléfono basta: una sombra es tan suave
  /// que al ampliarla no se nota, y se calcula cuatro veces más rápido.
  static double scaleFor(double devicePixelRatio) =>
      math.max(1, devicePixelRatio / 2);

  /// Cuántas imágenes se guardan como mucho (las tarjetas bajitas tienen
  /// cada una la suya).
  static const _limit = 24;

  static final _loading = <String, Future<ShadowSheet>>{};
  static final _ready = <String, ShadowSheet>{};

  /// [height]: alto en píxeles de una tarjeta bajita; sin él, la imagen que
  /// se estira.
  static String keyOf(
    List<BoxShadow> shadows,
    double radius,
    double scale, {
    int? height,
  }) => '${shadows.join('|')}|$radius|$scale|${height ?? 'alta'}';

  /// La imagen que le sirve a una tarjeta de [size], si ya está lista. Si no,
  /// la empieza a calcular y llama a [onReady] cuando lo esté.
  static ShadowSheet? lookup(
    List<BoxShadow> shadows,
    double radius,
    double scale,
    Size size, {
    required VoidCallback onReady,
  }) {
    final (:margin, :core) = shadowMeasures(shadows, radius, scale);
    if (size.width * scale < core) return null;
    final pixels = (size.height * scale).round();
    if (pixels < 1) return null;
    final height = pixels >= core ? null : pixels;
    final key = keyOf(shadows, radius, scale, height: height);
    final sheet = _ready[key];
    if (sheet != null) return sheet;
    if (_loading.containsKey(key) || _loading.length < _limit) {
      unawaited(
        load(
          shadows,
          radius,
          scale,
          height: height,
        ).then((_) => onReady(), onError: (Object _) {}),
      );
    }
    return null;
  }

  /// Calcula la imagen una sola vez por sombras, radio, escala y alto.
  static Future<ShadowSheet> load(
    List<BoxShadow> shadows,
    double radius,
    double scale, {
    int? height,
  }) {
    final key = keyOf(shadows, radius, scale, height: height);
    return _loading.putIfAbsent(key, () async {
      try {
        final bitmap = await compute(_bitmapOf, (
          shadows: shadows,
          radius: radius,
          scale: scale,
          height: height,
        ));
        final image = Completer<ui.Image>();
        ui.decodeImageFromPixels(
          bitmap.pixels,
          bitmap.width,
          bitmap.height,
          ui.PixelFormat.rgba8888,
          image.complete,
        );
        final sheet = ShadowSheet._(await image.future, scale, bitmap.margin);
        _ready[key] = sheet;
        return sheet;
      } on Object {
        // Se puede volver a intentar; mientras, va el BoxShadow.
        unawaited(_loading.remove(key));
        rethrow;
      }
    });
  }

  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(1 / scale)
      ..drawImageNine(
        image,
        // La fila y la columna del medio son las que se estiran.
        Rect.fromLTWH(image.width ~/ 2 - 1.0, image.height ~/ 2 - 1.0, 2, 2),
        Rect.fromLTWH(
          -margin.toDouble(),
          -margin.toDouble(),
          size.width * scale + 2 * margin,
          size.height * scale + 2 * margin,
        ),
        Paint()..filterQuality = FilterQuality.low,
      )
      ..restore();
  }
}

/// Píxeles de una tarjeta con sombras, en RGBA premultiplicado.
typedef ShadowBitmap = ({Uint8List pixels, int width, int height, int margin});

ShadowBitmap _bitmapOf(
  ({List<BoxShadow> shadows, double radius, double scale, int? height}) spec,
) => shadowBitmap(spec.shadows, spec.radius, spec.scale, height: spec.height);

/// A [scale] píxeles por unidad: [margin], lo que las sombras salen de la
/// tarjeta, y [core], el lado mínimo de una tarjeta cuya fila y columna del
/// medio no reciben nada de las esquinas (y por eso se pueden estirar).
@visibleForTesting
({int margin, int core}) shadowMeasures(
  List<BoxShadow> shadows,
  double radius,
  double scale,
) {
  var reach = 0.0;
  for (final s in shadows) {
    reach = math.max(
      reach,
      3 * s.blurSigma * scale +
          s.spreadRadius.abs() * scale +
          math.max(s.offset.dx.abs(), s.offset.dy.abs()) * scale,
    );
  }
  return (
    margin: reach.ceil() + 2,
    core: (2 * radius * scale).ceil() + (2 * reach).ceil() + 2,
  );
}

/// Calcula las sombras de una tarjeta con esquinas de [radius] como las pinta
/// un `BoxDecoration`: cada sombra es la tarjeta corrida, agrandada y
/// difuminada (gaussiana), y se pintan en orden, una sobre otra.
///
/// La tarjeta es cuadrada, del lado mínimo para estirarla; con [height]
/// (píxeles), tiene ese alto y solo se estira a lo ancho.
@visibleForTesting
ShadowBitmap shadowBitmap(
  List<BoxShadow> shadows,
  double radius,
  double scale, {
  int? height,
}) {
  final (:margin, :core) = shadowMeasures(shadows, radius, scale);
  final r = radius * scale;
  final cardHeight = height ?? core;
  final width = core + 2 * margin;
  final rows = cardHeight + 2 * margin;

  // Premultiplicado, de 0 a 1.
  final red = Float32List(width * rows);
  final green = Float32List(width * rows);
  final blue = Float32List(width * rows);
  final alpha = Float32List(width * rows);

  for (final s in shadows) {
    final cover = _cover(
      width,
      rows,
      Rect.fromLTWH(
        margin + s.offset.dx * scale,
        margin + s.offset.dy * scale,
        core.toDouble(),
        cardHeight.toDouble(),
      ).inflate(s.spreadRadius * scale),
      r,
    );
    _blur(cover, width, rows, s.blurSigma * scale);
    final c = s.color;
    for (var i = 0; i < cover.length; i++) {
      final a = cover[i] * c.a;
      if (a == 0) continue;
      final keep = 1 - a;
      red[i] = c.r * a + red[i] * keep;
      green[i] = c.g * a + green[i] * keep;
      blue[i] = c.b * a + blue[i] * keep;
      alpha[i] = a + alpha[i] * keep;
    }
  }

  final pixels = Uint8List(width * rows * 4);
  int byte(double v) => (v.clamp(0, 1) * 255).round();
  for (var i = 0; i < alpha.length; i++) {
    pixels[i * 4] = byte(red[i]);
    pixels[i * 4 + 1] = byte(green[i]);
    pixels[i * 4 + 2] = byte(blue[i]);
    pixels[i * 4 + 3] = byte(alpha[i]);
  }
  return (pixels: pixels, width: width, height: rows, margin: margin);
}

/// Cuánto de cada píxel cubre el rectángulo redondeado (4 × 4 muestras).
Float32List _cover(int width, int height, Rect box, double radius) {
  final r = math.min(radius, box.shortestSide / 2);
  final out = Float32List(width * height);
  const samples = 4;
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      var inside = 0;
      for (var sy = 0; sy < samples; sy++) {
        final py = y + (sy + 0.5) / samples;
        if (py < box.top || py > box.bottom) continue;
        for (var sx = 0; sx < samples; sx++) {
          final px = x + (sx + 0.5) / samples;
          if (px < box.left || px > box.right) continue;
          final dx = px - px.clamp(box.left + r, box.right - r);
          final dy = py - py.clamp(box.top + r, box.bottom - r);
          if (dx * dx + dy * dy <= r * r) inside++;
        }
      }
      out[y * width + x] = inside / (samples * samples);
    }
  }
  return out;
}

/// Difuminado gaussiano de [sigma] píxeles, primero en filas y luego en
/// columnas (da lo mismo que en dos dimensiones a la vez).
void _blur(Float32List values, int width, int height, double sigma) {
  if (sigma < 0.5) return;
  final reach = (3 * sigma).ceil();
  final weights = Float32List(2 * reach + 1);
  var total = 0.0;
  for (var i = -reach; i <= reach; i++) {
    final w = math.exp(-(i * i) / (2 * sigma * sigma));
    weights[i + reach] = w;
    total += w;
  }
  for (var i = 0; i < weights.length; i++) {
    weights[i] /= total;
  }
  // En filas: a recorre filas y b columnas. En columnas, al revés.
  for (final byRows in [true, false]) {
    final lines = byRows ? height : width;
    final length = byRows ? width : height;
    final line = Float32List(length);
    int at(int a, int b) => byRows ? a * width + b : b * width + a;
    for (var a = 0; a < lines; a++) {
      for (var b = 0; b < length; b++) {
        var sum = 0.0;
        for (var k = -reach; k <= reach; k++) {
          final c = b + k;
          if (c < 0 || c >= length) continue;
          sum += weights[k + reach] * values[at(a, c)];
        }
        line[b] = sum;
      }
      for (var b = 0; b < length; b++) {
        values[at(a, b)] = line[b];
      }
    }
  }
}

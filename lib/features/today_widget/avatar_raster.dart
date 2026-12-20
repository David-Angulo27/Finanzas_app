import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart' show getCrc32;

import '../profile/avatar/avatar_3d.dart';

/// Convierte el avatar en una imagen PNG sin usar la tarjeta gráfica (D82).
///
/// Con `Picture.toImage`, en algunos teléfonos quedaban en la imagen bloques
/// de la anterior: un brazo de menos, la cara a trozos. Aquí cada píxel se
/// calcula, así que sale igual en todos, y con los bordes suaves.
abstract final class AvatarRaster {
  /// Muestras por lado de cada píxel: 4 × 4 suavizan los bordes.
  static const _samples = 4;

  static Uint8List png(
    AvatarMesh mesh,
    int width,
    int height, {
    ({double x, double y, double rx, double ry})? shadow,
  }) => _encode(pixels(mesh, width, height, shadow: shadow), width, height);

  /// RGBA, sin multiplicar por la transparencia.
  static Uint8List pixels(
    AvatarMesh mesh,
    int width,
    int height, {
    ({double x, double y, double rx, double ry})? shadow,
  }) {
    final w = width * _samples, h = height * _samples;
    final fine = Uint32List(w * h);
    for (var i = 0; i < mesh.indices.length; i += 3) {
      _triangle(fine, w, h, mesh, i);
    }
    final out = Uint8List(width * height * 4);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        var r = 0, g = 0, b = 0, covered = 0;
        for (var sy = 0; sy < _samples; sy++) {
          final row = (y * _samples + sy) * w + x * _samples;
          for (var sx = 0; sx < _samples; sx++) {
            final c = fine[row + sx];
            if (c == 0) continue;
            covered++;
            r += (c >> 16) & 0xFF;
            g += (c >> 8) & 0xFF;
            b += c & 0xFF;
          }
        }
        final body = covered / (_samples * _samples);
        final below = shadow == null || covered == _samples * _samples
            ? 0.0
            : _shade(x + 0.5, y + 0.5, shadow) * (1 - body);
        final alpha = body + below;
        if (alpha <= 0) continue;
        // La sombra es negra: solo oscurece.
        final k = covered == 0 ? 0.0 : body / alpha / covered;
        final at = (y * width + x) * 4;
        out[at] = (r * k).round();
        out[at + 1] = (g * k).round();
        out[at + 2] = (b * k).round();
        out[at + 3] = (alpha * 255).round();
      }
    }
    return out;
  }

  /// Sombra ovalada que se desvanece hacia el borde.
  static double _shade(
    double x,
    double y,
    ({double x, double y, double rx, double ry}) s,
  ) {
    final dx = (x - s.x) / s.rx, dy = (y - s.y) / s.ry;
    final t = ((1.25 - math.sqrt(dx * dx + dy * dy)) / 0.6).clamp(0.0, 1.0);
    return 0.25 * t * t * (3 - 2 * t);
  }

  /// Rellena un triángulo, fila por fila, encima de lo que haya (la malla ya
  /// viene de lejos a cerca).
  static void _triangle(Uint32List to, int w, int h, AvatarMesh mesh, int at) {
    double xOf(int i) => mesh.positions[mesh.indices[at + i] * 2] * _samples;
    double yOf(int i) =>
        mesh.positions[mesh.indices[at + i] * 2 + 1] * _samples;
    final xs = [xOf(0), xOf(1), xOf(2)], ys = [yOf(0), yOf(1), yOf(2)];
    final color = mesh.colors[mesh.indices[at]] & 0xFFFFFFFF;
    final top = ys.reduce(math.min), bottom = ys.reduce(math.max);
    final first = math.max(0, (top - 0.5).ceil());
    final last = math.min(h - 1, (bottom - 0.5).ceil() - 1);
    for (var row = first; row <= last; row++) {
      final y = row + 0.5;
      var left = double.infinity, right = double.negativeInfinity;
      for (var i = 0; i < 3; i++) {
        final j = (i + 1) % 3;
        final y0 = ys[i], y1 = ys[j];
        if ((y0 <= y) == (y1 <= y)) continue;
        final x = xs[i] + (xs[j] - xs[i]) * (y - y0) / (y1 - y0);
        left = math.min(left, x);
        right = math.max(right, x);
      }
      if (left > right) continue;
      final from = math.max(0, (left - 0.5).ceil());
      final to0 = math.min(w, (right - 0.5).ceil());
      if (from < to0) to.fillRange(row * w + from, row * w + to0, color);
    }
  }

  static Uint8List _encode(Uint8List rgba, int width, int height) {
    // Cada fila empieza por su filtro: ninguno.
    final rows = Uint8List((width * 4 + 1) * height);
    for (var y = 0; y < height; y++) {
      rows.setRange(
        y * (width * 4 + 1) + 1,
        (y + 1) * (width * 4 + 1),
        rgba,
        y * width * 4,
      );
    }
    final out = BytesBuilder()
      ..add(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);
    void chunk(String type, List<int> data) {
      final body = [...type.codeUnits, ...data];
      out
        ..add(_int32(data.length))
        ..add(body)
        ..add(_int32(getCrc32(body)));
    }

    // 8 bits por color, con transparencia.
    chunk('IHDR', [..._int32(width), ..._int32(height), 8, 6, 0, 0, 0]);
    chunk('IDAT', zlib.encode(rows));
    chunk('IEND', const []);
    return out.toBytes();
  }

  static Uint8List _int32(int value) =>
      Uint8List(4)..buffer.asByteData().setUint32(0, value);
}

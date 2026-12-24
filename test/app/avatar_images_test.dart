import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/features/today_widget/avatar_images.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Pixels = ({int width, int height, ByteData rgba});

Future<_Pixels> _decode(Uint8List png) async {
  final codec = await ui.instantiateImageCodec(png);
  final image = (await codec.getNextFrame()).image;
  final data = await image.toByteData(
    format: ui.ImageByteFormat.rawStraightRgba,
  );
  return (width: image.width, height: image.height, rgba: data!);
}

int _alpha(_Pixels p, int x, int y) =>
    p.rgba.getUint8((y * p.width + x) * 4 + 3);

/// Verde del saco, en cualquiera de sus tonos.
bool _sleeve(_Pixels p, int x, int y) {
  final at = (y * p.width + x) * 4;
  final r = p.rgba.getUint8(at), g = p.rgba.getUint8(at + 1);
  final b = p.rgba.getUint8(at + 2);
  return _alpha(p, x, y) == 255 && g > r + 30 && g > b + 20;
}

/// Imágenes del avatar para los widgets (D82).
void main() {
  for (final style in AvatarStyle.values) {
    testWidgets('$style: completo, sin cortes y con el brazo a la vista', (
      tester,
    ) async {
      await tester.runAsync(() async {
        final images = await AvatarImages.draw(AvatarConfig.of(style));
        for (final (png, peeks) in [
          (images.standing, false),
          (images.waving, false),
          (images.peek, true),
          (images.peekWaving, true),
        ]) {
          final p = await _decode(png);
          // Nada toca los bordes, salvo el de abajo si se asoma.
          for (var x = 0; x < p.width; x++) {
            expect(_alpha(p, x, 0), 0, reason: 'arriba');
            if (!peeks) expect(_alpha(p, x, p.height - 1), 0, reason: 'abajo');
          }
          for (var y = 0; y < p.height; y++) {
            expect(_alpha(p, 0, y), 0, reason: 'izquierda');
            expect(_alpha(p, p.width - 1, y), 0, reason: 'derecha');
          }
          if (peeks) {
            expect(_alpha(p, p.width ~/ 2, p.height - 1), 255);
            // Bordes suaves: hay píxeles a medio cubrir.
            var soft = 0;
            for (var i = 3; i < p.rgba.lengthInBytes; i += 4) {
              final a = p.rgba.getUint8(i);
              if (a > 0 && a < 255) soft++;
            }
            expect(soft, greaterThan(500));
          }
        }

        // Al saludar, la manga se ve a la izquierda, donde quieto no hay nada.
        for (final (still, waving) in [
          (images.standing, images.waving),
          (images.peek, images.peekWaving),
        ]) {
          final a = await _decode(still), b = await _decode(waving);
          var arm = 0;
          for (var y = 0; y < b.height; y++) {
            for (var x = 0; x < b.width ~/ 2; x++) {
              if (_sleeve(b, x, y) && !_sleeve(a, x, y)) arm++;
            }
          }
          // En centésimas de la imagen.
          // Los brazos del modelo de D108 son más delgados, y el cabello crespo
          // largo tapa una parte.
          expect(arm * 100 / (b.width * b.height), greaterThan(0.6));
        }
      });
    });
  }

  testWidgets('la misma elección da siempre la misma imagen', (tester) async {
    await tester.runAsync(() async {
      final config = AvatarConfig.of(AvatarStyle.femaleCurly);
      final a = await AvatarImages.draw(config);
      await AvatarImages.draw(AvatarConfig.defaults);
      final b = await AvatarImages.draw(config);
      expect(b.standing, a.standing);
      expect(b.waving, a.waving);
      expect(b.peek, a.peek);
      expect(b.peekWaving, a.peekWaving);
    });
  });
}

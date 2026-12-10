import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/theme/avatar_palette.dart';
import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_3d.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_model.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_models.dart';
import 'package:finanzas_app/features/profile/avatar/glb_reader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Los avatares 3D (D65): el lector de los modelos y su dibujo.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Uint8List bytes(AvatarStyle style) =>
      File(AvatarModels.asset(style)).readAsBytesSync();

  for (final style in AvatarStyle.values) {
    group(style.label, () {
      test('el modelo trae la cabeza, el cuerpo y los materiales que se '
          'personalizan', () {
        final shapes = GlbReader.read(bytes(style));
        expect({for (final s in shapes) s.node}, {'Cabeza', 'Cuerpo'});
        final materials = {for (final s in shapes) s.material};
        expect(
          materials,
          containsAll(['Piel', 'Pelo', 'PeloOscuro', 'Cejas', 'Ojos']),
        );
        // Los nombres que no conoce la paleta se quedan con su color.
        for (final fixed in ['Buzo', 'Pantalon', 'OjoBlanco', 'Sonrisa']) {
          expect(materials, contains(fixed));
          expect(AvatarPalette.colorOf(fixed, AvatarConfig.of(style)), isNull);
        }
      });

      test('queda listo con sus dos brazos y sin demasiadas caras', () {
        final model = AvatarModel.parse(bytes(style));
        expect(model.head, isNotNull);
        expect(model.body, isNotNull);
        expect(model.leftArm, isNotNull);
        expect(model.rightArm, isNotNull);
        // Para que se mueva fluido en un teléfono modesto.
        expect(model.faceCount, inInclusiveRange(300, 1300));
      });
    });
  }

  test('un archivo que no es un modelo se rechaza', () {
    expect(() => GlbReader.read(Uint8List(4)), throwsFormatException);
    expect(() => GlbReader.read(Uint8List(64)), throwsFormatException);
  });

  /// Los colores que aparecen al dibujarlo de frente.
  Future<Set<int>> colors(
    AvatarConfig config, {
    AvatarPose pose = const AvatarPose(yaw: 0, headYaw: 0),
  }) async {
    const size = Size(300, 480);
    final recorder = ui.PictureRecorder();
    AvatarPainter(
      await AvatarModels.load(config.style),
      config,
      AvatarFraming.full,
      pose,
    ).paint(Canvas(recorder), size);
    final image = await recorder.endRecording().toImage(300, 480);
    final data = await image.toByteData();
    image.dispose();
    return {for (var i = 0; i < data!.lengthInBytes; i += 4) data.getUint32(i)};
  }

  testWidgets('cambiar un color cambia solo lo suyo', (tester) async {
    await tester.runAsync(() async {
      final base = AvatarConfig.of(AvatarStyle.maleStraight);
      final before = await colors(base);
      for (final changed in [
        base.copyWith(skinTone: 4),
        base.copyWith(hairColor: 4),
        base.copyWith(eyeColor: 4),
      ]) {
        final after = await colors(changed);
        expect(after.difference(before), isNotEmpty);
        // La ropa y lo demás no cambian.
        expect(after.intersection(before).length, greaterThan(8));
      }
    });
  });

  testWidgets('se dibuja en cualquier postura y tamaño', (tester) async {
    await tester.runAsync(() async {
      for (final style in AvatarStyle.values) {
        for (var yaw = -3.0; yaw <= 3; yaw += 0.75) {
          final seen = await colors(
            AvatarConfig.of(style),
            pose: AvatarPose(
              yaw: yaw,
              headYaw: 0.3,
              headPitch: 0.1,
              headRoll: 0.1,
              leftArm: 2,
              rightArm: yaw > 0 ? 2 : 0,
              lift: 0.4,
              squash: 0.1,
              blink: 1,
            ),
          );
          expect(seen.length, greaterThan(8));
        }
      }
    });
    await tester.pumpWidget(
      Center(
        child: SizedBox.square(
          dimension: 0,
          child: Avatar3d(config: AvatarConfig.defaults),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });
}

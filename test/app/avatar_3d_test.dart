import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/theme/avatar_palette.dart';
import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_3d.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_models.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_rig.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Los avatares 3D (D65, D108): el archivo con los cuatro, su esqueleto, sus
/// animaciones y su dibujo.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final rig = AvatarRig.parse(File(AvatarModels.asset).readAsBytesSync());

  test('el archivo trae los cuatro avatares, con teléfono y con trofeo', () {
    for (final style in AvatarStyle.values) {
      for (final item in AvatarItem.values) {
        final variant = AvatarModels.variant(rig, style, item);
        expect(
          rig.variants[variant],
          '${AvatarModels.name(style)}${item.suffix}',
        );
      }
    }
  });

  test('cada animación existe y dura lo que se espera', () {
    for (final clip in AvatarClip.values) {
      final found = rig.clips[clip.file];
      expect(found, isNotNull, reason: clip.file);
      expect(found!.duration, closeTo(clip.seconds, 0.01), reason: clip.file);
    }
  });

  test('cada variante queda armada en partes y sin demasiadas caras', () {
    for (var v = 0; v < rig.variants.length; v++) {
      final parts = rig.parts(v);
      expect(parts, isNotEmpty, reason: rig.variants[v]);
      var faces = 0;
      void count(RigNode? node) {
        if (node == null) return;
        faces += node.faces.length;
        count(node.back);
        count(node.front);
      }

      for (final part in parts) {
        count(part.tree);
      }
      // Para que se mueva fluido en un teléfono modesto.
      expect(faces, lessThan(6000), reason: rig.variants[v]);
    }
  });

  test('las piernas no tienen tapa arriba: se vería encima del pantalón', () {
    final legs = {rig.node('pierna_L'), rig.node('pierna_R')};
    for (var v = 0; v < rig.variants.length; v++) {
      for (final part in rig.parts(v).where((p) => legs.contains(p.node))) {
        final faces = <RigFace>[];
        void collect(RigNode? node) {
          if (node == null) return;
          faces.addAll(node.faces);
          collect(node.back);
          collect(node.front);
        }

        collect(part.tree);
        var top = double.negativeInfinity;
        for (final f in faces) {
          for (var i = 1; i < f.points.length; i += 3) {
            top = top < f.points[i] ? f.points[i] : top;
          }
        }
        final caps = faces.where(
          (f) =>
              f.normal[1] > 0.9 &&
              [for (var i = 1; i < f.points.length; i += 3) f.points[i]]
                  .every((y) => y > top - 0.02),
        );
        expect(caps, isEmpty, reason: rig.variants[v]);
      }
    }
  });

  test('el teléfono y el trofeo solo aparecen en su variante', () {
    final object = rig.node('objeto');
    bool hasObject(AvatarStyle style, AvatarItem item) => rig
        .parts(AvatarModels.variant(rig, style, item))
        .any((p) => p.node == object);
    for (final style in AvatarStyle.values) {
      expect(hasObject(style, AvatarItem.none), isFalse);
      expect(hasObject(style, AvatarItem.phone), isTrue);
      expect(hasObject(style, AvatarItem.trophy), isTrue);
    }
  });

  test('los colores que se personalizan tienen nombre en la paleta', () {
    for (final name in ['Piel', 'Pelo', 'Cejas', 'Ojos']) {
      expect(rig.materials, contains(name));
      expect(
        AvatarPalette.colorOf(name, AvatarConfig.defaults),
        isNotNull,
        reason: name,
      );
    }
    // Los nombres que no conoce la paleta se quedan con su color.
    for (final fixed in ['Buzo', 'Pantalon', 'OjoBlanco']) {
      expect(rig.materials, contains(fixed));
      expect(AvatarPalette.colorOf(fixed, AvatarConfig.defaults), isNull);
    }
  });

  test('un archivo que no es un modelo se rechaza', () {
    expect(() => AvatarRig.parse(Uint8List(4)), throwsFormatException);
    expect(() => AvatarRig.parse(Uint8List(64)), throwsFormatException);
  });

  /// Los colores que aparecen al dibujarlo.
  Future<Set<int>> colors(
    AvatarConfig config, {
    AvatarPose pose = const AvatarPose(yaw: 0, headYaw: 0),
    AvatarItem item = AvatarItem.none,
  }) async {
    const size = Size(300, 480);
    final recorder = ui.PictureRecorder();
    AvatarPainter(
      rig,
      config,
      AvatarFraming.full,
      pose,
      item: item,
    ).paint(Canvas(recorder), size);
    final image = await recorder.endRecording().toImage(300, 480);
    final data = await image.toByteData();
    image.dispose();
    return {for (var i = 0; i < data!.lengthInBytes; i += 4) data.getUint32(i)};
  }

  testWidgets('cambiar un color cambia solo lo suyo', (tester) async {
    await tester.runAsync(() async {
      for (final style in AvatarStyle.values) {
        final base = AvatarConfig.of(style);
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
      }
    });
  });

  testWidgets('se dibuja en cualquier animación, postura y tamaño', (
    tester,
  ) async {
    await tester.runAsync(() async {
      for (final style in AvatarStyle.values) {
        for (final clip in AvatarClip.values) {
          for (var yaw = -3.0; yaw <= 3; yaw += 1.5) {
            final seen = await colors(
              AvatarConfig.of(style),
              pose: AvatarPose(
                clip: clip,
                time: clip.seconds * (yaw + 3) / 6,
                yaw: yaw,
                headYaw: 0.3,
                headPitch: 0.1,
                headRoll: 0.1,
                lift: 0.4,
                squash: 0.1,
                blink: 1,
              ),
              item: clip.index.isEven ? AvatarItem.trophy : AvatarItem.phone,
            );
            // En "objeto_solo" se ve solo el objeto, girando.
            final least = clip == AvatarClip.objectAlone ? 2 : 8;
            expect(
              seen.length,
              greaterThan(least),
              reason: '$style $clip $yaw',
            );
          }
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

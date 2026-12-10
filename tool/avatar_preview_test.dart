// Genera una hoja con los avatares 3D para revisarlos (D65). No es parte de
// la suite de pruebas:
//   flutter test tool/avatar_preview_test.dart --dart-define=OUT=<ruta.png>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_3d.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_models.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('hoja de avatares', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    await tester.runAsync(AvatarModels.loadAll);
    for (final style in AvatarStyle.values) {
      // ignore: avoid_print
      print('${style.label}: ${AvatarModels.peek(style)!.faceCount} caras');
    }
    tester.view.physicalSize = const Size(3400, 2300);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    const poses = [
      AvatarPose(),
      AvatarPose(yaw: 0.45, headYaw: 0.35),
      AvatarPose(yaw: 0, headYaw: -0.45, headPitch: 0.15),
      AvatarPose(yaw: 0.1, rightArm: 2.4, headRoll: 0.12, lift: 0.3),
      AvatarPose(yaw: 1.5),
      AvatarPose(yaw: 3.0, squash: 0.1),
    ];
    const tones = [(0, 4, 4), (4, 0, 1), (2, 3, 3)];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: const Color(0xFFE8EEF5),
              child: Column(
                children: [
                  for (final style in AvatarStyle.values)
                    Row(
                      children: [
                        for (final pose in poses)
                          SizedBox(
                            width: 180,
                            height: 270,
                            child: Avatar3d(
                              config: AvatarConfig.of(style),
                              framing: AvatarFraming.full,
                              pose: pose,
                            ),
                          ),
                        for (final (s, h, e) in [(null, null, null), ...tones])
                          Padding(
                            padding: const EdgeInsets.all(6),
                            child: ClipOval(
                              child: ColoredBox(
                                color: const Color(0xFFC9E8B5),
                                child: SizedBox.square(
                                  dimension: s == null ? 200 : 110,
                                  child: Avatar3d(
                                    config: AvatarConfig.of(style).copyWith(
                                      skinTone: s,
                                      hairColor: h,
                                      eyeColor: e,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(out).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}

// Genera una hoja con los avatares voxel para revisarlos (D52). No es parte
// de la suite de pruebas:
//   flutter test tool/avatar_preview_test.dart --dart-define=OUT=<ruta.png>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/features/profile/avatar/voxel_avatar.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('hoja de avatares', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    tester.view.physicalSize = const Size(1500, 1300);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    const combos = [(0, 4, 4), (1, 0, 0), (2, 2, 2), (3, 1, 3), (4, 0, 1)];
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Align(
          alignment: Alignment.topLeft,
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: const Color(0xFFFEF7F2),
              child: Column(
                children: [
                  for (final style in AvatarStyle.values)
                    Row(
                      children: [
                        for (final (s, h, e) in combos)
                          SizedBox(
                            width: 240,
                            height: 240,
                            child: VoxelAvatar(
                              config: AvatarConfig(
                                style: style,
                                skinTone: s,
                                hairColor: h,
                                eyeColor: e,
                              ),
                            ),
                          ),
                        // Pequeño, en círculo, como en el inicio (36 dp × 2,5).
                        Padding(
                          padding: const EdgeInsets.all(20),
                          child: ClipOval(
                            child: ColoredBox(
                              color: const Color(0xFFE3E9BD),
                              child: SizedBox(
                                width: 90,
                                height: 90,
                                child: VoxelAvatar(
                                  config: AvatarConfig(
                                    style: style,
                                    skinTone: 2,
                                    hairColor: 1,
                                    eyeColor: 1,
                                  ),
                                  framing: AvatarFraming.face,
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
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File(out).writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  });
}

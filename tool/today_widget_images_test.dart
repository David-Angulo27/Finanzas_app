// Genera las imágenes de los widgets de la pantalla de inicio (D71, D82). No es parte
// de la suite de pruebas:
//   flutter test tool/today_widget_images_test.dart --dart-define=OUT=<carpeta>
// - widget_avatar_*.png: el personaje genérico, para cuando aún no hay uno.
// - today_widget_preview.png y today_widget_square_preview.png: el menú de widgets en Android 11 o anterior.
//   Todos van en android/app/src/main/res/drawable-nodpi/.
// - hoja.png: todos los personajes, para revisarlos.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/theme/palette.dart';
import 'package:finanzas_app/data/io/widget_bridge.dart';
import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/features/today_widget/avatar_images.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

const _out = String.fromEnvironment('OUT');

Future<void> _save(String name, ui.Image image) async {
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  File('$_out/$name').writeAsBytesSync(data!.buffer.asUint8List());
}

Future<ui.Image> _decode(Uint8List png) async =>
    (await (await ui.instantiateImageCodec(png)).getNextFrame()).image;

Future<void> _loadRoboto() async {
  final fonts =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/'
      'material_fonts';
  final loader = FontLoader('Roboto');
  for (final name in ['roboto-regular.ttf', 'roboto-bold.ttf']) {
    loader.addFont(
      File('$fonts/$name').readAsBytes().then(ByteData.sublistView),
    );
  }
  await loader.load();
}

void main() {
  testWidgets('personajes', (tester) async {
    if (_out.isEmpty) return;
    await tester.runAsync(() async {
      final generic = await AvatarImages.draw(AvatarConfig.defaults);
      File('$_out/widget_avatar_standing.png')
          .writeAsBytesSync(generic.standing);
      File('$_out/widget_avatar_waving.png').writeAsBytesSync(generic.waving);
      File('$_out/widget_avatar_peek.png').writeAsBytesSync(generic.peek);
      File('$_out/widget_avatar_peek_waving.png')
          .writeAsBytesSync(generic.peekWaving);

      const width = 1800.0, row = 580.0;
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      for (final (i, style) in AvatarStyle.values.indexed) {
        final images = await AvatarImages.draw(AvatarConfig.of(style));
        canvas.drawRect(
          ui.Rect.fromLTWH(0, i * row, width, row),
          ui.Paint()..color = i.isEven ? AppPalette.paper : AppPalette.graphite,
        );
        var x = 0.0;
        for (final png in [
          images.standing,
          images.waving,
          images.peek,
          images.peekWaving,
        ]) {
          final image = await _decode(png);
          canvas.drawImage(image, ui.Offset(x, i * row + 20), ui.Paint());
          x += image.width;
        }
      }
      await _save(
        'hoja.png',
        await recorder.endRecording().toImage(
          width.round(),
          (AvatarStyle.values.length * row).round(),
        ),
      );
    });
  });

  const label = TextStyle(
    fontFamily: 'Roboto',
    fontSize: 13,
    color: AppPalette.inkSoft,
  );
  final line = label.copyWith(color: AppPalette.ink);
  final total = line.copyWith(fontSize: 26, fontWeight: FontWeight.bold);

  /// Guarda [child], con las esquinas del widget, en un cuadro de [size].
  Future<void> preview(
    WidgetTester tester,
    String name,
    Size size,
    Uint8List Function(WidgetAvatar) image,
    Widget Function(ui.Image) child,
  ) async {
    if (_out.isEmpty) return;
    await tester.runAsync(_loadRoboto);
    final avatar = (await tester.runAsync(
      () async =>
          _decode(image(await AvatarImages.draw(AvatarConfig.defaults))),
    ))!;
    tester.view.physicalSize = size * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: key,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: AppPalette.paper,
              borderRadius: BorderRadius.circular(24),
            ),
            child: child(avatar),
          ),
        ),
      ),
    );
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await tester.runAsync(
      () async => _save(name, await boundary.toImage(pixelRatio: 3)),
    );
  }

  testWidgets('vista previa del largo', (tester) async {
    await preview(
      tester,
      'today_widget_preview.png',
      const Size(340, 160),
      (images) => images.standing,
      (avatar) => Padding(
        padding: const EdgeInsets.only(left: 18, right: 6),
        child: Row(
          children: [
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Gastos de hoy', style: label),
                  Text(r'$36.500', style: total),
                  for (final (name, amount) in [
                    ('Almuerzo', r'$22.000'),
                    ('Transporte', r'$8.500'),
                    ('Café', r'$6.000'),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Row(
                        children: [
                          Expanded(child: Text(name, style: line)),
                          Text(amount, style: line),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 112,
              height: 148,
              child: RawImage(image: avatar, fit: BoxFit.contain),
            ),
          ],
        ),
      ),
    );
  });

  testWidgets('vista previa del cuadrado', (tester) async {
    await preview(
      tester,
      'today_widget_square_preview.png',
      const Size(160, 160),
      (images) => images.peek,
      (avatar) => Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Column(
          children: [
            const Text('Gastos de hoy', style: label),
            Text(r'$36.500', style: total),
            const SizedBox(height: 4),
            Expanded(
              child: RawImage(
                image: avatar,
                fit: BoxFit.contain,
                alignment: Alignment.bottomCenter,
              ),
            ),
          ],
        ),
      ),
    );
  });
}

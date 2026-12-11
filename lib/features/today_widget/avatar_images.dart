import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../data/io/widget_bridge.dart';
import '../../domain/profile/avatar_config.dart';
import '../profile/avatar/avatar_3d.dart';
import '../profile/avatar/avatar_model.dart';
import '../profile/avatar/avatar_models.dart';

/// Dibuja el avatar en imágenes para el widget, que no puede mostrar 3D. Usa
/// el mismo dibujo que la app.
abstract final class AvatarImages {
  /// Sube al cambiar las poses: se vuelven a dibujar en todos los teléfonos.
  static const _version = 1;

  static const _full = ui.Size(520, 680);
  static const _head = ui.Size(320, 320);

  /// Mira un poco desde arriba, de lado.
  static const _pitch = 0.2;
  static const _standing = AvatarPose(yaw: -0.5, headYaw: 0.12);
  static const _waving = AvatarPose(
    yaw: -0.42,
    headYaw: 0.1,
    headRoll: 0.08,
    rightArm: 2.05,
  );

  static String keyOf(AvatarConfig config) => '${config.key}:$_version';

  static Future<WidgetAvatar> draw(AvatarConfig config) async {
    final model = await AvatarModels.load(config.style);
    Future<Uint8List> full(AvatarPose pose) =>
        _png(model, config, AvatarFraming.full, pose, _full, shadow: true);
    return (
      standing: await full(_standing),
      waving: await full(_waving),
      head: await _png(model, config, AvatarFraming.head, _standing, _head),
    );
  }

  static Future<Uint8List> _png(
    AvatarModel model,
    AvatarConfig config,
    AvatarFraming framing,
    AvatarPose pose,
    ui.Size size, {
    bool shadow = false,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    if (shadow) {
      canvas.drawOval(
        ui.Rect.fromCenter(
          center: ui.Offset(size.width / 2, size.height * 0.945),
          width: size.height * 0.36,
          height: size.height * 0.075,
        ),
        ui.Paint()
          ..color = const ui.Color(0x40000000)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 8),
      );
    }
    AvatarPainter(
      model,
      config,
      framing,
      pose,
      pitch: _pitch,
    ).paint(canvas, size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      size.width.round(),
      size.height.round(),
    );
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
      picture.dispose();
    }
  }
}

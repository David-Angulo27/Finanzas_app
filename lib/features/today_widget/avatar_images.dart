import 'dart:isolate';
import 'dart:typed_data';
import 'dart:ui' as ui;

import '../../data/io/widget_bridge.dart';
import '../../domain/profile/avatar_config.dart';
import '../profile/avatar/avatar_3d.dart';
import '../profile/avatar/avatar_models.dart';
import 'avatar_raster.dart';

/// Dibuja el avatar en imágenes para los widgets, que no pueden mostrar 3D.
/// Usa la misma figura que la app.
abstract final class AvatarImages {
  /// Sube al cambiar las poses o el dibujo: se rehacen en todos los teléfonos.
  static const _version = 3;

  /// De cuerpo completo (widget largo) y asomado desde abajo (cuadrado).
  static const _full = ui.Size(416, 544);
  static const _peek = ui.Size(480, 360);

  /// Mira un poco desde arriba, de lado.
  static const _pitch = 0.2;
  static const _standing = AvatarPose(yaw: -0.5, headYaw: 0.12);

  /// Con la mano en alto: en una imagen quieta, el saludo del archivo (D108)
  /// apenas se notaría. Con el cabello largo gira hacia el otro lado: así el
  /// brazo queda delante y el cabello no lo tapa.
  static AvatarPose _waving(AvatarConfig config) => switch (config.style) {
    AvatarStyle.femaleStraight || AvatarStyle.femaleCurly => const AvatarPose(
      yaw: 0.2,
      headYaw: -0.05,
      headRoll: 0.08,
      rightArm: 1.95,
    ),
    AvatarStyle.maleStraight || AvatarStyle.maleCurly => const AvatarPose(
      yaw: -0.42,
      headYaw: 0.1,
      headRoll: 0.08,
      rightArm: 2.05,
    ),
  };

  static String keyOf(AvatarConfig config) => '${config.key}:$_version';

  static Future<WidgetAvatar> draw(AvatarConfig config) async {
    final rig = await AvatarModels.load();
    final waving = _waving(config);
    AvatarMesh mesh(AvatarFraming framing, AvatarPose pose, ui.Size size) =>
        AvatarPainter(rig, config, framing, pose, pitch: _pitch).mesh(size);
    return _rasterize(
      standing: mesh(AvatarFraming.full, _standing, _full),
      waving: mesh(AvatarFraming.full, waving, _full),
      peek: mesh(AvatarFraming.peek, _standing, _peek),
      peekWaving: mesh(AvatarFraming.peek, waving, _peek),
    );
  }

  /// Aparte, para no frenar la pantalla.
  static Future<WidgetAvatar> _rasterize({
    required AvatarMesh standing,
    required AvatarMesh waving,
    required AvatarMesh peek,
    required AvatarMesh peekWaving,
  }) => Isolate.run(
    () => (
      standing: _png(standing, _full, shadow: true),
      waving: _png(waving, _full, shadow: true),
      peek: _png(peek, _peek),
      peekWaving: _png(peekWaving, _peek),
    ),
  );

  static Uint8List _png(AvatarMesh mesh, ui.Size size, {bool shadow = false}) =>
      AvatarRaster.png(
        mesh,
        size.width.round(),
        size.height.round(),
        shadow: shadow
            ? (
                x: size.width / 2,
                y: size.height * 0.945,
                rx: size.height * 0.18,
                ry: size.height * 0.0375,
              )
            : null,
      );
}

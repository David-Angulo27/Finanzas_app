import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'avatar_3d.dart';

/// Los gestos del avatar: en el recorrido (D65) y en la bandeja (D81).
enum AvatarMove {
  wave(1500),
  nod(800),
  jump(800),
  spin(1000),
  cheer(1500);

  const AvatarMove(this._milliseconds);

  final int _milliseconds;

  Duration get duration => Duration(milliseconds: _milliseconds);

  /// La postura en el momento [t] del gesto, de 0 a 1 (en los extremos, de
  /// pie), mirando hacia [look]: −1, a la izquierda; 1, a la derecha.
  AvatarPose at(double t, {double look = 0}) {
    var yaw = look * 0.34;
    var headPitch = 0.0, headRoll = 0.0, lift = 0.0, squash = 0.0;
    var leftArm = 0.0, rightArm = 0.0;
    if (t > 0 && t < 1) {
      var height = 0.0;
      var hop = t;
      switch (this) {
        case AvatarMove.jump:
          height = 0.75;
        case AvatarMove.spin:
          height = 0.8;
          yaw += 2 * math.pi * Curves.easeInOutCubic.transform(t);
        case AvatarMove.nod:
          headPitch = 0.2 * math.sin(t * 4 * math.pi) * (1 - t);
        case AvatarMove.wave:
          height = 0.4;
          hop = t * 2.2;
          final up = _hold(t, 0.2);
          final arm = up * (2.0 + 0.3 * math.sin(t * 10 * math.pi));
          // Saluda con el brazo de afuera.
          if (look < 0) {
            leftArm = arm;
          } else {
            rightArm = arm;
          }
          headRoll = (look < 0 ? -0.1 : 0.1) * up;
        case AvatarMove.cheer:
          height = 0.65;
          hop = t < 0.5 ? t * 2 : t * 2 - 1;
          leftArm = rightArm =
              _hold(t, 0.15) * (2.1 + 0.2 * math.sin(t * 8 * math.pi));
      }
      if (height > 0) (lift, squash) = _jump(hop, height);
    }
    return AvatarPose(
      yaw: yaw,
      headYaw: look * 0.24,
      headPitch: headPitch,
      headRoll: headRoll,
      leftArm: leftArm,
      rightArm: rightArm,
      lift: lift,
      squash: squash,
    );
  }

  /// Sube de 0 a 1, se sostiene y vuelve a 0.
  static double _hold(double t, double edge) =>
      Curves.easeInOut.transform((math.min(t, 1 - t) / edge).clamp(0.0, 1.0));

  /// Un salto: se agacha, sube y amortigua. Altura y aplastamiento.
  static (double, double) _jump(double t, double height) {
    if (t <= 0 || t >= 1) return (0, 0);
    if (t < 0.2) return (0, 0.13 * math.sin(math.pi * t / 0.2));
    if (t < 0.72) {
      final u = (t - 0.2) / 0.52;
      return (height * 4 * u * (1 - u), -0.05 * math.sin(math.pi * u));
    }
    return (0, 0.11 * math.sin(math.pi * (t - 0.72) / 0.28));
  }
}

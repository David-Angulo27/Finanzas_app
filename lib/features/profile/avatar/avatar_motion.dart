import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'avatar_3d.dart';

/// Los gestos del avatar: en el recorrido (D65), en Inicio (D81) y en los
/// logros. Casi todos son animaciones del archivo (D108); asentir, saltar y
/// girar se hacen aquí, sobre "reposo", moviendo la cabeza y el cuerpo.
enum AvatarMove {
  wave(clip: AvatarClip.wave),
  cheer(clip: AvatarClip.cheer),
  nod(milliseconds: 800),
  jump(milliseconds: 800),
  spin(milliseconds: 1000),

  /// Con el trofeo en alto (al ganar un logro).
  raise(clip: AvatarClip.objectRaise),

  /// Con el teléfono en la mano, usándolo.
  usePhone(clip: AvatarClip.objectUse),

  /// Mostrando lo que tiene en la mano.
  show(clip: AvatarClip.objectShow);

  const AvatarMove({this.clip, this.milliseconds});

  /// La animación del archivo; sin ella, el gesto se hace sobre "reposo".
  final AvatarClip? clip;

  /// Lo que dura el gesto hecho aquí.
  final int? milliseconds;

  Duration get duration =>
      clip?.duration ?? Duration(milliseconds: milliseconds!);

  /// La postura en el momento [t] del gesto, de 0 a 1 (en los extremos, de
  /// pie), mirando hacia [look]: −1, a la izquierda; 1, a la derecha.
  AvatarPose at(double t, {double look = 0}) {
    var yaw = look * 0.34;
    final headYaw = look * 0.24;
    var headPitch = 0.0, lift = 0.0, squash = 0.0;
    final inside = t > 0 && t < 1;
    if (clip case final clip?) {
      return AvatarPose(
        clip: inside ? clip : AvatarClip.idle,
        time: inside ? t * clip.seconds : 0,
        yaw: yaw,
        headYaw: headYaw,
        // En el archivo, "saludar" lleva la mano a la altura del pecho; donde
        // el avatar se asoma (Inicio) no se vería. El brazo sube por encima
        // del hombro y se mece; lo demás es la animación del archivo.
        rightArm: this == AvatarMove.wave ? _raisedHand(t) : 0,
      );
    }
    if (inside) {
      switch (this) {
        case AvatarMove.nod:
          headPitch = 0.2 * math.sin(t * 4 * math.pi) * (1 - t);
        case AvatarMove.jump:
          (lift, squash) = _jump(t, 0.75);
        case AvatarMove.spin:
          yaw += 2 * math.pi * Curves.easeInOutCubic.transform(t);
          (lift, squash) = _jump(t, 0.8);
        default:
          break;
      }
    }
    return AvatarPose(
      time: inside ? t * duration.inMilliseconds / 1000 : 0,
      yaw: yaw,
      headYaw: headYaw,
      headPitch: headPitch,
      lift: lift,
      squash: squash,
    );
  }

  /// El brazo del saludo: sube, se mece tres veces y baja.
  static double _raisedHand(double t) {
    if (t <= 0 || t >= 1) return 0;
    final e = Curves.easeInOut.transform(
      math.min(1.0, math.min(t / 0.15, (1 - t) / 0.12)),
    );
    // Nunca 0 dentro del gesto: 0 es "lo que diga la animación".
    return math.max(0.01, e * (2.35 + 0.3 * math.sin(t * 6 * math.pi)));
  }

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

import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/onboarding_palette.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../profile/avatar/avatar_3d.dart';
import '../../profile/avatar/avatar_motion.dart';

/// Si el avatar se mueve solo mientras nadie toca (respira y parpadea). Las
/// pruebas lo apagan: con algo moviéndose siempre, nunca terminarían.
final idleMotionProvider = Provider<bool>((_) => true);

/// Dónde va cada paso del recorrido: la bienvenida, seis pantallas con lo que
/// hace la app (D110) y la configuración de D95, desde la cuenta.
abstract final class OnboardingSteps {
  static const firstFeature = 1;
  static const features = 6;
  static const account = firstFeature + features;
  static const avatar = account + 1;
  static const currency = avatar + 1;
  static const accounts = currency + 1;
  static const preferences = accounts + 1;
  static const pin = preferences + 1;
  static const count = pin + 1;
}

/// Cómo se acomoda el avatar en cada paso.
final class HeroSpot {
  const HeroSpot({
    this.stage = 0.46,
    this.x = 0.5,
    this.look = 0,
    this.move = AvatarMove.jump,
    this.turn = false,
    this.item = AvatarItem.none,
    this.rest = AvatarClip.idle,
  });

  /// Parte del alto que ocupa el escenario (lo demás es texto).
  final double stage;

  /// Alto del escenario en un paso de alto [height]: en pantallas bajas cede
  /// espacio a los textos.
  double stageHeight(double height) =>
      height * stage * (0.8 + 0.2 * ((height - 440) / 160).clamp(0.0, 1.0));

  /// Dónde se para, de lado a lado.
  final double x;

  /// Hacia dónde mira: −1, el contenido está a su izquierda; 1, a la derecha.
  final double look;

  final AvatarMove move;

  /// Da una vuelta completa al llegar deslizando.
  final bool turn;

  /// Lo que tiene en la mano: el teléfono donde se habla de él y el trofeo
  /// en los logros (D110).
  final AvatarItem item;

  /// Animación del archivo mientras espera; dura 2,4 s, como "reposo", para
  /// repetirse sin saltos.
  final AvatarClip rest;

  /// Los pasos del recorrido: la bienvenida, seis pantallas con lo que hace
  /// la app (D110) y los siete de D95 desde la cuenta. En los de
  /// configuración el escenario es más bajo: abajo van tarjetas y secciones.
  static const all = [
    HeroSpot(stage: 0.36, x: 0.37, move: AvatarMove.wave),
    HeroSpot(
      stage: 0.44,
      x: 0.26,
      look: 1,
      move: AvatarMove.show,
      item: AvatarItem.phone,
      rest: AvatarClip.objectUse,
    ),
    HeroSpot(
      stage: 0.44,
      x: 0.74,
      look: -1,
      move: AvatarMove.show,
      item: AvatarItem.phone,
      rest: AvatarClip.objectUse,
    ),
    HeroSpot(stage: 0.44, x: 0.26, look: 1, move: AvatarMove.nod),
    HeroSpot(stage: 0.44, x: 0.74, look: -1),
    HeroSpot(
      stage: 0.44,
      x: 0.26,
      look: 1,
      move: AvatarMove.show,
      item: AvatarItem.phone,
      rest: AvatarClip.objectUse,
    ),
    HeroSpot(
      stage: 0.44,
      x: 0.74,
      look: -1,
      move: AvatarMove.raise,
      item: AvatarItem.trophy,
      rest: AvatarClip.objectHold,
    ),
    HeroSpot(stage: 0.33, x: 0.36, look: 1, move: AvatarMove.nod),
    HeroSpot(stage: 0.32),
    HeroSpot(stage: 0.27, x: 0.2, look: 1, turn: true),
    HeroSpot(stage: 0.25, x: 0.8, look: -1, move: AvatarMove.wave),
    HeroSpot(stage: 0.25, x: 0.2, look: 1, move: AvatarMove.nod),
    HeroSpot(x: 0.3, look: 1, move: AvatarMove.cheer),
  ];

  /// Ancho que usa el contenido, centrado en pantallas anchas.
  static double contentWidth(double width) => math.min(width, 520);
}

/// El avatar del recorrido (D65): uno solo que pasa de un paso a otro
/// siguiendo el dedo. Respira, parpadea, gira hacia el contenido, camina a
/// saltitos mientras se desliza y reacciona al llegar.
class OnboardingHero extends ConsumerStatefulWidget {
  const OnboardingHero({
    required this.page,
    required this.config,
    this.spin,
    super.key,
  });

  /// Posición del recorrido, con decimales mientras se desliza.
  final ValueNotifier<double> page;
  final AvatarConfig config;

  /// Giro que le da el usuario en el paso del avatar.
  final ValueNotifier<double>? spin;

  @override
  ConsumerState<OnboardingHero> createState() => OnboardingHeroState();
}

class OnboardingHeroState extends ConsumerState<OnboardingHero>
    with TickerProviderStateMixin {
  late final _idle = AnimationController(
    vsync: this,
    // Tres vueltas de la animación de reposo, sin saltos al repetir.
    duration: const Duration(milliseconds: 7200),
  );
  late final _reaction = AnimationController(vsync: this);
  AvatarMove _move = AvatarMove.jump;
  bool _still = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _still = MediaQuery.disableAnimationsOf(context);
    if (_still || !ref.read(idleMotionProvider)) {
      _idle.stop();
    } else if (!_idle.isAnimating) {
      _idle.repeat();
    }
  }

  @override
  void dispose() {
    _idle.dispose();
    _reaction.dispose();
    super.dispose();
  }

  /// Reacciona, salvo que el sistema pida quitar las animaciones.
  void react(AvatarMove move) {
    if (_still) return;
    _move = move;
    _reaction
      ..duration = move.duration
      ..forward(from: 0);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

  AvatarPose _pose(HeroSpot from, HeroSpot to, double t) {
    final e = Curves.easeInOut.transform(t);
    final look = _lerp(from.look, to.look, e);
    final move = _move.at(
      !_still && _reaction.isAnimating ? _reaction.value : 0,
      look: look,
    );
    var AvatarPose(:clip, :time, :yaw, :headYaw, :headRoll, :lift, :squash) =
        move;
    var blink = 0.0;
    // Mientras espera, la animación del paso más cercano: con el teléfono,
    // lo usa; con el trofeo, lo sostiene (D110).
    final resting = clip == AvatarClip.idle;
    if (resting) clip = (t < 0.5 ? from : to).rest;

    if (!_still) {
      // Al deslizar: mira hacia donde va y avanza a saltitos.
      final way = (to.x - from.x).sign;
      yaw += way * 0.7 * math.sin(math.pi * t);
      lift += 0.3 * math.sin(2 * math.pi * t).abs();
      squash -= 0.04 * math.sin(2 * math.pi * t).abs();
      if (to.turn) yaw += 2 * math.pi * e;

      // En reposo: la animación del archivo (respira y se mece), mira un poco
      // a los lados y parpadea.
      if (resting) time = (_idle.value * 7.2) % clip.seconds;
      final phase = _idle.value * 2 * math.pi;
      yaw += 0.035 * math.sin(phase);
      headRoll += 0.03 * math.sin(phase);
      headYaw += 0.05 * math.sin(phase + 1);
      for (final at in const [0.22, 0.61, 0.66]) {
        blink = math.max(blink, 1 - (_idle.value - at).abs() / 0.014);
      }
      blink = blink.clamp(0.0, 1.0);
    }
    return AvatarPose(
      clip: clip,
      time: time,
      yaw: yaw,
      headYaw: headYaw,
      headPitch: move.headPitch,
      headRoll: headRoll,
      rightArm: move.rightArm,
      lift: lift,
      squash: squash,
      blink: blink,
    );
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, constraints) => AnimatedBuilder(
            animation: Listenable.merge([
              widget.page,
              widget.spin,
              _idle,
              _reaction,
            ]),
            builder: (context, _) => _scene(constraints.biggest),
          ),
        ),
      ),
    ),
  );

  Widget _scene(Size size) {
    const spots = HeroSpot.all;
    final page = widget.page.value.clamp(0.0, spots.length - 1.0);
    final index = math.min(page.floor(), spots.length - 2);
    final t = page - index;
    final from = spots[index], to = spots[index + 1];
    final e = Curves.easeInOut.transform(t);

    var pose = _pose(from, to, t);
    if (widget.spin case final spin?) {
      final weight = (1 - (page - OnboardingSteps.avatar).abs()).clamp(
        0.0,
        1.0,
      );
      if (weight > 0) pose = pose.turned(spin.value * weight);
    }

    final stage = _lerp(
      from.stageHeight(size.height),
      to.stageHeight(size.height),
      e,
    );
    final height = stage * 0.96;
    final width = height * 0.66;
    final x =
        size.width / 2 +
        (_lerp(from.x, to.x, e) - 0.5) * HeroSpot.contentWidth(size.width);
    final shadow = width * 0.5 * (1 - 0.45 * pose.lift.clamp(0.0, 1.0));
    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Un resplandor detrás lo separa del fondo.
        Positioned(
          left: x - height * 0.6,
          top: stage - height * 1.1,
          width: height * 1.2,
          height: height * 1.2,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: RadialGradient(
                colors: [
                  // En el primer paso taparía a los otros personajes.
                  Color.lerp(
                    OnboardingPalette.glowEnd,
                    OnboardingPalette.glow,
                    page.clamp(0.0, 1.0),
                  )!,
                  OnboardingPalette.glowEnd,
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: x - shadow / 2,
          top: stage - height * 0.082,
          width: shadow,
          height: height * 0.055,
          child: const DecoratedBox(
            decoration: ShapeDecoration(
              color: OnboardingPalette.shadow,
              shape: OvalBorder(),
            ),
          ),
        ),
        Positioned(
          left: x - width / 2,
          top: stage - height,
          width: width,
          height: height,
          child: Avatar3d(
            config: widget.config,
            framing: AvatarFraming.full,
            pose: pose,
            // Lo toma o lo guarda a mitad de camino, en el aire.
            item: (t < 0.5 ? from : to).item,
          ),
        ),
      ],
    );
  }
}

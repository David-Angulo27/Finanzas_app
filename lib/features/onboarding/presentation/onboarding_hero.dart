import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/onboarding_palette.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../profile/avatar/avatar_3d.dart';

/// Si el avatar se mueve solo mientras nadie toca (respira y parpadea). Las
/// pruebas lo apagan: con algo moviéndose siempre, nunca terminarían.
final idleMotionProvider = Provider<bool>((_) => true);

/// Lo que hace el avatar al llegar a un paso o al tocarlo.
enum HeroMove { wave, nod, jump, spin, cheer }

/// Cómo se acomoda el avatar en cada paso.
final class HeroSpot {
  const HeroSpot({
    this.stage = 0.46,
    this.x = 0.5,
    this.look = 0,
    this.move = HeroMove.jump,
    this.turn = false,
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

  final HeroMove move;

  /// Da una vuelta completa al llegar deslizando.
  final bool turn;

  /// Los pasos del recorrido.
  static const all = [
    HeroSpot(stage: 0.45, x: 0.37, move: HeroMove.wave),
    HeroSpot(stage: 0.33, x: 0.36, look: 1, move: HeroMove.nod),
    HeroSpot(stage: 0.32),
    HeroSpot(x: 0.2, look: 1, turn: true),
    HeroSpot(x: 0.8, look: -1, move: HeroMove.wave),
    HeroSpot(x: 0.2, look: 1, move: HeroMove.nod),
    HeroSpot(x: 0.8, look: -1),
    HeroSpot(x: 0.2, look: 1, move: HeroMove.wave),
    HeroSpot(x: 0.8, look: -1, move: HeroMove.nod, turn: true),
    HeroSpot(x: 0.22, look: 1),
    HeroSpot(x: 0.3, look: 1, move: HeroMove.cheer),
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
    duration: const Duration(seconds: 6),
  );
  late final _reaction = AnimationController(vsync: this);
  HeroMove _move = HeroMove.jump;
  bool _still = false;

  /// Paso donde el usuario puede girarlo.
  static const _avatarStep = 2;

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
  void react(HeroMove move) {
    if (_still) return;
    _move = move;
    _reaction
      ..duration = Duration(
        milliseconds: switch (move) {
          HeroMove.wave || HeroMove.cheer => 1500,
          HeroMove.spin => 1000,
          _ => 800,
        },
      )
      ..forward(from: 0);
  }

  static double _lerp(double a, double b, double t) => a + (b - a) * t;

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

  AvatarPose _pose(HeroSpot from, HeroSpot to, double t) {
    final e = Curves.easeInOut.transform(t);
    final look = _lerp(from.look, to.look, e);
    var yaw = look * 0.34;
    var headYaw = look * 0.24;
    var headPitch = 0.0, headRoll = 0.0, lift = 0.0, squash = 0.0;
    var leftArm = 0.0, rightArm = 0.0, blink = 0.0;

    if (!_still) {
      // Al deslizar: mira hacia donde va y avanza a saltitos.
      final way = (to.x - from.x).sign;
      yaw += way * 0.7 * math.sin(math.pi * t);
      lift += 0.3 * math.sin(2 * math.pi * t).abs();
      squash -= 0.04 * math.sin(2 * math.pi * t).abs();
      if (to.turn) yaw += 2 * math.pi * e;

      // En reposo: respira, se mece y parpadea.
      final phase = _idle.value * 2 * math.pi;
      squash += 0.013 * math.sin(2 * phase);
      yaw += 0.035 * math.sin(phase);
      headRoll += 0.03 * math.sin(phase);
      headYaw += 0.05 * math.sin(phase + 1);
      for (final at in const [0.22, 0.61, 0.66]) {
        blink = math.max(blink, 1 - (_idle.value - at).abs() / 0.014);
      }
      blink = blink.clamp(0.0, 1.0);

      final r = _reaction.isAnimating ? _reaction.value : 0.0;
      if (r > 0) {
        var height = 0.0;
        var hop = r;
        switch (_move) {
          case HeroMove.jump:
            height = 0.75;
          case HeroMove.spin:
            height = 0.8;
            yaw += 2 * math.pi * Curves.easeInOutCubic.transform(r);
          case HeroMove.nod:
            headPitch += 0.2 * math.sin(r * 4 * math.pi) * (1 - r);
          case HeroMove.wave:
            height = 0.4;
            hop = r * 2.2;
            final up = _hold(r, 0.2);
            final arm = up * (2.0 + 0.3 * math.sin(r * 10 * math.pi));
            // Saluda con el brazo de afuera.
            if (look < 0) {
              leftArm = arm;
            } else {
              rightArm = arm;
            }
            headRoll += (look < 0 ? -0.1 : 0.1) * up;
          case HeroMove.cheer:
            height = 0.65;
            hop = r < 0.5 ? r * 2 : r * 2 - 1;
            leftArm = rightArm =
                _hold(r, 0.15) * (2.1 + 0.2 * math.sin(r * 8 * math.pi));
        }
        final (up, down) = _jump(hop, height);
        if (height > 0) {
          lift += up;
          squash += down;
        }
      }
    }
    return AvatarPose(
      yaw: yaw,
      headYaw: headYaw,
      headPitch: headPitch,
      headRoll: headRoll,
      leftArm: leftArm,
      rightArm: rightArm,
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
      final weight = (1 - (page - _avatarStep).abs()).clamp(0.0, 1.0);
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
          ),
        ),
      ],
    );
  }
}

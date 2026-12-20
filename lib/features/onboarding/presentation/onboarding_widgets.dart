import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/onboarding_palette.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../profile/avatar/avatar_motion.dart';
import 'onboarding_hero.dart';

/// Piezas comunes del recorrido inicial (D57, D65): el escenario con su
/// fondo de color, el encabezado, los puntos de avance, los botones y el
/// movimiento de cada paso.

/// Lo que comparten los pasos: por dónde va el recorrido y qué pasa al tocar
/// el avatar.
class StepScope extends InheritedWidget {
  const StepScope({
    required this.page,
    required this.onHeroTap,
    required super.child,
    super.key,
  });

  final ValueNotifier<double> page;
  final VoidCallback onHeroTap;

  static StepScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StepScope>()!;

  @override
  bool updateShouldNotify(StepScope old) =>
      old.page != page || old.onHeroTap != onHeroTap;
}

/// Escenario: fondo de color, encabezado, los pasos ([child]) con el avatar
/// por delante y lo de abajo ([footer]).
class OnboardingScene extends StatefulWidget {
  const OnboardingScene({
    required this.page,
    required this.avatar,
    required this.child,
    this.heroKey,
    this.spin,
    this.onSkip,
    this.footer,
    super.key,
  });

  final ValueNotifier<double> page;
  final AvatarConfig avatar;
  final Widget child;

  /// Para que la página haga reaccionar al avatar.
  final GlobalKey<OnboardingHeroState>? heroKey;
  final ValueNotifier<double>? spin;
  final VoidCallback? onSkip;
  final Widget? footer;

  @override
  State<OnboardingScene> createState() => _OnboardingSceneState();
}

class _OnboardingSceneState extends State<OnboardingScene> {
  late final _hero = widget.heroKey ?? GlobalKey<OnboardingHeroState>();
  int _taps = 0;

  /// Cada toque, una reacción distinta.
  void _tapHero() {
    const moves = [AvatarMove.jump, AvatarMove.wave, AvatarMove.spin];
    _hero.currentState?.react(moves[_taps++ % moves.length]);
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: OnboardingPalette.theme,
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Scaffold(
        backgroundColor: OnboardingPalette.pages.first.$2,
        body: Stack(
          children: [
            Positioned.fill(
              child: RepaintBoundary(
                child: CustomPaint(painter: _Backdrop(widget.page)),
              ),
            ),
            SafeArea(
              child: Column(
                children: [
                  OnboardingHeader(onSkip: widget.onSkip),
                  Expanded(
                    child: StepScope(
                      page: widget.page,
                      onHeroTap: _tapHero,
                      child: Stack(
                        clipBehavior: Clip.none,
                        children: [
                          Positioned.fill(child: widget.child),
                          Positioned.fill(
                            child: OnboardingHero(
                              key: _hero,
                              page: widget.page,
                              config: widget.avatar,
                              spin: widget.spin,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  ?widget.footer,
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// El degradado del paso y unos círculos que se mueven más despacio que el
/// contenido, para dar profundidad.
class _Backdrop extends CustomPainter {
  _Backdrop(this.page) : super(repaint: page);

  final ValueNotifier<double> page;

  /// Dónde empieza (x, y), radio (por ancho) y velocidad de cada círculo.
  static const _circles = [
    (0.15, 0.16, 0.34, 0.22),
    (0.62, 0.40, 0.22, 0.42),
    (1.10, 0.10, 0.18, 0.60),
    (1.45, 0.72, 0.38, 0.30),
  ];

  /// Al salir por un lado vuelven a entrar por el otro.
  static const _loop = 1.9;

  @override
  void paint(Canvas canvas, Size size) {
    final (top, bottom) = OnboardingPalette.at(page.value);
    final all = Offset.zero & size;
    canvas.drawRect(
      all,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, OnboardingPalette.fade],
          colors: [top, bottom],
        ).createShader(all),
    );
    final paint = Paint()..color = OnboardingPalette.on.withValues(alpha: 0.09);
    for (final (x, y, radius, speed) in _circles) {
      final at = (x - page.value * speed) % _loop - (_loop - 1) / 2;
      canvas.drawCircle(
        Offset(at * size.width, y * size.height),
        radius * size.width,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Backdrop old) => old.page != page;
}

/// Logo y nombre de Hoymoni.
class BrandWordmark extends StatelessWidget {
  const BrandWordmark({super.key});

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Hoymoni',
    header: true,
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Image.asset('assets/brand/logo.png', width: 30, height: 30),
        const SizedBox(width: 6),
        Text(
          'Hoymoni',
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: OnboardingPalette.on,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
          ),
        ),
      ],
    ),
  );
}

/// Encabezado: marca al centro y, si se puede, "Omitir" a la derecha.
class OnboardingHeader extends StatelessWidget {
  const OnboardingHeader({this.onSkip, super.key});

  final VoidCallback? onSkip;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 56,
    width: double.infinity,
    child: Stack(
      alignment: Alignment.center,
      children: [
        const BrandWordmark(),
        if (onSkip != null)
          Positioned(
            right: 4,
            child: TextButton(
              key: const Key('onboarding-skip'),
              onPressed: onSkip,
              child: const Text('Omitir'),
            ),
          ),
      ],
    ),
  );
}

/// Puntos de avance: el actual se alarga, siguiendo el dedo.
class StepDots extends StatelessWidget {
  const StepDots({
    required this.count,
    required this.index,
    required this.page,
    super.key,
  });

  final int count;
  final int index;
  final ValueNotifier<double> page;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Paso ${index + 1} de $count',
    excludeSemantics: true,
    child: SizedBox(
      height: 8,
      child: AnimatedBuilder(
        animation: page,
        builder: (context, _) => Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < count; i++)
              () {
                final near = (1 - (page.value - i).abs()).clamp(0.0, 1.0);
                return Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: 7 + 17 * near,
                  height: 7,
                  decoration: BoxDecoration(
                    color: OnboardingPalette.on.withValues(
                      alpha: 0.4 + 0.6 * near,
                    ),
                    borderRadius: BorderRadius.circular(4),
                  ),
                );
              }(),
          ],
        ),
      ),
    ),
  );
}

/// "Atrás" y "Siguiente →" (o la acción principal del paso).
class StepNav extends StatelessWidget {
  const StepNav({
    required this.nextLabel,
    required this.onNext,
    this.onBack,
    super.key,
  });

  final String nextLabel;
  final VoidCallback? onNext;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final next = FilledButton(
      key: const Key('onboarding-next'),
      onPressed: onNext,
      style: FilledButton.styleFrom(minimumSize: const Size(132, 50)),
      // En pantallas muy angostas (o con letra grande) se reduce, no se sale.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(nextLabel),
            const SizedBox(width: 8),
            const Icon(Icons.arrow_forward, size: 20),
          ],
        ),
      ),
    );
    if (onBack == null) return Center(heightFactor: 1, child: next);
    return Row(
      children: [
        TextButton.icon(
          key: const Key('onboarding-back'),
          onPressed: onBack,
          icon: const Icon(Icons.chevron_left),
          label: const Text('Atrás'),
          style: TextButton.styleFrom(minimumSize: const Size(0, 50)),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Align(alignment: Alignment.centerRight, child: next),
        ),
      ],
    );
  }
}

/// Un paso: arriba el escenario, donde se para el avatar y va la ilustración
/// ([art]), y abajo los textos, que se pueden deslizar si no caben.
class OnboardingStep extends StatelessWidget {
  const OnboardingStep({
    required this.step,
    required this.children,
    this.art,
    this.stage,
    super.key,
  });

  final int step;
  final List<Widget> children;

  /// Ilustración: al lado del avatar o, si él va en el centro, detrás.
  final Widget? art;

  /// Controles sobre el escenario (en lugar de "tocar al avatar").
  final Widget? stage;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = constraints.biggest;
      final spot = HeroSpot.all[step];
      final stageHeight = spot.stageHeight(size.height);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: stageHeight,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                if (stage == null)
                  Positioned.fill(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      excludeFromSemantics: true,
                      onTap: StepScope.of(context).onHeroTap,
                    ),
                  ),
                if (art case final art?)
                  Positioned.fromRect(
                    rect: _artArea(size.width, stageHeight, spot),
                    child: IgnorePointer(
                      child: Drift(step: step, distance: 150, child: art),
                    ),
                  ),
                if (stage case final stage?)
                  Positioned.fill(
                    child: Drift(step: step, distance: 60, child: stage),
                  ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) => SingleChildScrollView(
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 8,
                ),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: math.max(0, constraints.maxHeight - 16),
                  ),
                  child: Center(
                    heightFactor: 1,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 520),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < children.length; i++)
                            Drift(
                              step: step,
                              distance: 50 + math.min(i, 4) * 45,
                              child: children[i],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    },
  );

  /// Espacio que deja libre el avatar.
  static Rect _artArea(double width, double height, HeroSpot spot) {
    final content = HeroSpot.contentWidth(width);
    final left = (width - content) / 2;
    if (spot.look == 0) return Rect.fromLTWH(left, 0, content, height);
    const margin = 16.0;
    final edge = left + content * (spot.x + 0.2 * spot.look);
    return spot.look > 0
        ? Rect.fromLTRB(edge, 8, left + content - margin, height - 8)
        : Rect.fromLTRB(left + margin, 8, edge, height - 8);
  }
}

/// Paralaje: mientras se desliza, [child] se adelanta [distance] puntos y se
/// desvanece. Cada pieza de un paso con una distancia distinta: llegan
/// escalonadas, siguiendo el dedo.
class Drift extends StatelessWidget {
  const Drift({
    required this.step,
    required this.distance,
    required this.child,
    super.key,
  });

  final int step;
  final double distance;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final page = StepScope.of(context).page;
    return AnimatedBuilder(
      animation: page,
      builder: (context, child) {
        final away = (step - page.value).clamp(-1.0, 1.0);
        return Opacity(
          opacity: (1 - away.abs() * 1.3).clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(away * distance, 0),
            child: child,
          ),
        );
      },
      child: RepaintBoundary(child: child),
    );
  }
}

/// Título grande del paso.
class StepTitle extends StatelessWidget {
  const StepTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
        color: OnboardingPalette.on,
        fontSize: 30,
        fontWeight: FontWeight.w800,
        height: 1.12,
        letterSpacing: -0.6,
      ),
    ),
  );
}

/// Texto explicativo del paso.
class StepText extends StatelessWidget {
  const StepText(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyLarge
          ?.copyWith(color: OnboardingPalette.on, height: 1.35),
    ),
  );
}

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// Piezas comunes del recorrido inicial (D57): encabezado con la marca,
/// indicador de pasos, botones de abajo y la aparición suave de cada paso.

/// Logo y nombre de Hoymoni, como en el encabezado de la referencia.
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
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: -0.4),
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

/// Puntos de avance: el actual se alarga.
class StepDots extends StatelessWidget {
  const StepDots({required this.count, required this.index, super.key});

  final int count;
  final int index;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Paso ${index + 1} de $count',
      excludeSemantics: true,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          for (var i = 0; i < count; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              margin: const EdgeInsets.symmetric(horizontal: 3),
              width: i == index ? 20 : 7,
              height: 7,
              decoration: BoxDecoration(
                color: i == index ? scheme.primary : scheme.outlineVariant,
                borderRadius: BorderRadius.circular(4),
              ),
            ),
        ],
      ),
    );
  }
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
    if (onBack == null) return Center(child: next);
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

/// Contenido de un paso: centrado en vertical y desplazable si no cabe
/// (teléfonos pequeños o letra grande). Cada hijo aparece con un fundido
/// corto, uno tras otro, mientras la página se desliza.
class OnboardingStep extends StatelessWidget {
  const OnboardingStep({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => ArtScale(
      // Ilustraciones más grandes en teléfonos altos y más compactas en los
      // pequeños, para que el paso llene la pantalla sin desbordarse.
      value: (constraints.maxHeight / 600).clamp(0.72, 1.4),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight - 16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < children.length; i++)
                Reveal(order: i, child: children[i]),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Escala de las ilustraciones según el alto disponible del paso.
class ArtScale extends InheritedWidget {
  const ArtScale({required this.value, required super.child, super.key});

  final double value;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ArtScale>()?.value ?? 1;

  @override
  bool updateShouldNotify(ArtScale old) => old.value != value;
}

/// Título grande del paso.
class StepTitle extends StatelessWidget {
  const StepTitle(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.headlineMedium?.copyWith(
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          height: 1.35,
        ),
      ),
    );
  }
}

/// Aparición: de transparente a visible subiendo 12 px. Un solo
/// controlador; el retraso escalonado va dentro de la curva (sin
/// temporizadores). Sin movimiento si el sistema pide quitar animaciones.
class Reveal extends StatefulWidget {
  const Reveal({required this.order, required this.child, super.key});

  /// Posición en el paso: cada uno empieza 60 ms después (hasta 240 ms).
  final int order;
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  static const _run = 380;
  late final int _delay = math.min(widget.order, 4) * 60;
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: _run + _delay),
  );
  late final Animation<double> _progress = CurvedAnimation(
    parent: _controller,
    // Desaceleración exponencial: llega con decisión y se asienta suave.
    curve: Interval(
      _delay / (_run + _delay),
      1,
      curve: const Cubic(0.16, 1, 0.3, 1),
    ),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: _progress,
    child: AnimatedBuilder(
      animation: _progress,
      builder: (context, child) => Transform.translate(
        offset: Offset(0, 12 * (1 - _progress.value)),
        child: child,
      ),
      child: widget.child,
    ),
  );
}

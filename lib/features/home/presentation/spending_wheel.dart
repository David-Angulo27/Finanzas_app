import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_shapes.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/emoji_view.dart';

/// Una categoría de la ruleta.
typedef WheelSlice = ({
  String label,
  String? emoji,
  Money amount,
  int percent,
  Color color,
});

/// Abre la dona de gastos como una ruleta sobre el inicio (D62): crece desde
/// [from] (dónde está la dona, en la pantalla) hasta el centro. Devuelve
/// `true` si se pidió el informe completo; [onClosed] avisa cuando la dona ya
/// volvió a su lugar.
Future<bool> showSpendingWheel(
  BuildContext context, {
  required Rect from,
  required List<WheelSlice> slices,
  required Money total,
  required VoidCallback onClosed,
}) async {
  final still = MediaQuery.disableAnimationsOf(context);
  final route = PageRouteBuilder<bool>(
    opaque: false,
    transitionDuration: still
        ? Duration.zero
        : const Duration(milliseconds: 420),
    reverseTransitionDuration: still
        ? Duration.zero
        : const Duration(milliseconds: 320),
    pageBuilder: (_, animation, _) => _SpendingWheel(
      from: from,
      slices: slices,
      total: total,
      animation: animation,
    ),
  );
  unawaited(route.completed.then((_) => onClosed()));
  return await Navigator.of(context, rootNavigator: true).push(route) ?? false;
}

class _SpendingWheel extends StatefulWidget {
  const _SpendingWheel({
    required this.from,
    required this.slices,
    required this.total,
    required this.animation,
  });

  final Rect from;
  final List<WheelSlice> slices;
  final Money total;
  final Animation<double> animation;

  @override
  State<_SpendingWheel> createState() => _SpendingWheelState();
}

class _SpendingWheelState extends State<_SpendingWheel>
    with TickerProviderStateMixin {
  static const _turn = 2 * math.pi;

  /// Giro de la ruleta (radianes). Sin límites: puede dar varias vueltas.
  late final _angle = AnimationController.unbounded(
    vsync: this,
    value: _angleFor(0),
  )..addListener(_onTurned);

  /// Resalte de la porción elegida al pasar de una a otra.
  late final _emphasis = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  late final _zoom = CurvedAnimation(
    parent: widget.animation,
    curve: AppMotion.curve,
    reverseCurve: AppMotion.curve.flipped,
  );
  late final _controls = CurvedAnimation(
    parent: widget.animation,
    curve: const Interval(0.5, 1),
  );

  late final _repaint = Listenable.merge([_zoom, _angle, _emphasis]);
  int _selected = 0;
  int _before = 0;

  /// Cuánto se ha arrastrado el fondo hacia abajo para cerrar.
  double _pull = 0;
  bool _closing = false;

  @override
  void dispose() {
    _angle.dispose();
    _emphasis.dispose();
    _zoom.dispose();
    _controls.dispose();
    super.dispose();
  }

  /// Ángulo (desde arriba, en sentido horario) donde empieza cada porción y
  /// cuánto abarca, sin girar.
  (double, double) _span(int index) {
    final total = widget.total.minor;
    if (total <= 0) return (0, _turn);
    var before = 0;
    for (var i = 0; i < index; i++) {
      before += widget.slices[i].amount.minor;
    }
    return (
      _turn * before / total,
      _turn * widget.slices[index].amount.minor / total,
    );
  }

  /// Giro que deja la porción [index] centrada bajo el marcador, el más
  /// corto desde [near].
  double _angleFor(int index, [double near = 0]) {
    final (start, sweep) = _span(index);
    final target = -(start + sweep / 2);
    return target + ((near - target) / _turn).round() * _turn;
  }

  /// Porción que queda en [position] (desde arriba, en sentido horario).
  int _sliceAt(double position) {
    final p = (position - _angle.value) % _turn;
    for (var i = widget.slices.length - 1; i > 0; i--) {
      if (p >= _span(i).$1) return i;
    }
    return 0;
  }

  void _onTurned() {
    if (_closing) return;
    final index = _sliceAt(0);
    if (index == _selected) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _before = _selected;
      _selected = index;
    });
    unawaited(_emphasis.forward(from: 0));
  }

  void _turnTo(int index) {
    final target = _angleFor(index, _angle.value);
    if (MediaQuery.disableAnimationsOf(context)) {
      _angle.value = target;
      return;
    }
    unawaited(
      _angle.animateTo(
        target,
        duration: const Duration(milliseconds: 420),
        curve: AppMotion.curve,
      ),
    );
  }

  /// Sigue girando sola con el impulso del dedo y se acomoda en la porción
  /// donde se detenga.
  Future<void> _release(double velocity) async {
    if (!MediaQuery.disableAnimationsOf(context) && velocity.abs() > 0.6) {
      final spin = FrictionSimulation(
        0.22,
        _angle.value,
        velocity.clamp(-24, 24),
        tolerance: const Tolerance(velocity: 0.25),
      );
      try {
        await _angle.animateWith(spin).orCancel;
      } on TickerCanceled {
        return; // La tomó de nuevo con el dedo, o cerró.
      }
    }
    if (mounted && !_closing) _turnTo(_selected);
  }

  /// La dona vuelve a su lugar por el camino corto, sin deshacer vueltas.
  void _unwind() {
    _closing = true;
    final angle = _angle.value;
    _angle
      ..stop()
      ..value = angle - (angle / _turn).round() * _turn;
  }

  void _close({bool report = false}) {
    if (_closing) return;
    _unwind();
    Navigator.of(context).pop(report);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (didPop, _) {
      // Botón o gesto de volver de Android.
      if (didPop && !_closing) _unwind();
    },
    child: Material(
      type: MaterialType.transparency,
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.biggest;
          final diameter = math.min(
            math.min(size.width * 0.72, size.height * 0.46),
            360.0,
          );
          final target = Rect.fromCenter(
            center: Offset(size.width / 2, size.height * 0.46),
            width: diameter,
            height: diameter,
          );
          return Stack(
            children: [
              Positioned.fill(child: _backdrop(context)),
              AnimatedBuilder(
                animation: _repaint,
                builder: (context, _) => _wheel(context, target),
              ),
              // Botones: aparecen cuando la dona ya creció.
              Positioned(
                top: MediaQuery.viewPaddingOf(context).top + 8,
                right: 12,
                child: FadeTransition(
                  opacity: _controls,
                  child: _closeButton(context),
                ),
              ),
              Positioned(
                top: target.bottom + diameter * 0.12 + 24,
                left: 24,
                right: 24,
                child: Center(
                  child: FadeTransition(
                    opacity: _controls,
                    child: _reportButton(context),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _closeButton(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return IconButton.filled(
      key: const Key('wheel-close'),
      tooltip: 'Cerrar',
      style: IconButton.styleFrom(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
      ),
      onPressed: _close,
      icon: const Icon(Icons.close),
    );
  }

  Widget _reportButton(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TextButton(
      key: const Key('wheel-report'),
      style: TextButton.styleFrom(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.primary,
        padding: const EdgeInsets.symmetric(horizontal: 20),
      ),
      onPressed: () => _close(report: true),
      child: const Text('Ver informe completo'),
    );
  }

  /// El inicio, desenfocado y oscurecido. Tocarlo o arrastrarlo hacia abajo
  /// cierra.
  Widget _backdrop(BuildContext context) => GestureDetector(
    key: const Key('wheel-backdrop'),
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    onTap: _close,
    onVerticalDragUpdate: (d) =>
        setState(() => _pull = math.max(0, _pull + d.delta.dy)),
    onVerticalDragEnd: (d) {
      if (_pull > 90 || (d.primaryVelocity ?? 0) > 700) {
        _close();
      } else {
        setState(() => _pull = 0);
      }
    },
    child: AnimatedBuilder(
      animation: _zoom,
      builder: (context, _) => BackdropFilter(
        filter: ImageFilter.blur(
          sigmaX: 10 * _zoom.value,
          sigmaY: 10 * _zoom.value,
        ),
        child: ColoredBox(
          color: Theme.of(context).colorScheme.scrim
              .withValues(alpha: 0.55 * _zoom.value),
          child: const SizedBox.expand(),
        ),
      ),
    ),
  );

  Widget _wheel(BuildContext context, Rect target) {
    final scheme = Theme.of(context).colorScheme;
    final count = widget.slices.length;
    final t = _zoom.value;
    final rect = Rect.lerp(
      widget.from,
      target,
      t,
    )!.translate(0, _pull * 0.5 * t);
    // Disco de fondo: así la dona y sus textos se leen sobre lo oscurecido.
    final plate = rect.inflate(rect.width * 0.12 * t);
    final center = plate.size.center(Offset.zero);
    final slice = widget.slices[_selected];
    final next = (_selected + 1) % count;
    final previous = (_selected - 1) % count;
    return Positioned.fromRect(
      rect: plate,
      child: Semantics(
        key: const Key('wheel'),
        container: true,
        label: 'Ruleta de gastos',
        value: _describe(slice),
        increasedValue: _describe(widget.slices[next]),
        decreasedValue: _describe(widget.slices[previous]),
        onIncrease: () => _turnTo(next),
        onDecrease: () => _turnTo(previous),
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: scheme.surface.withValues(alpha: t),
          ),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanDown: (_) => _angle.stop(),
            onPanUpdate: (d) {
              final now = d.localPosition - center;
              final was = now - d.delta;
              if (now.distance < 8 || was.distance < 8) return;
              var delta = now.direction - was.direction;
              if (delta > math.pi) delta -= _turn;
              if (delta < -math.pi) delta += _turn;
              _angle.value += delta;
            },
            onPanEnd: (d) {
              final r = d.localPosition - center;
              final v = d.velocity.pixelsPerSecond;
              final radius2 = math.max(r.distanceSquared, 400.0);
              unawaited(_release((r.dx * v.dy - r.dy * v.dx) / radius2));
            },
            onPanCancel: () => unawaited(_release(0)),
            onTapUp: (d) {
              final r = d.localPosition - center;
              if (r.distance > plate.width / 2) return _close();
              // El centro es solo texto: no elige nada.
              if (r.distance < rect.width * 0.3) return;
              _turnTo(_sliceAt((r.direction + math.pi / 2) % _turn));
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox.fromSize(
                  size: rect.size,
                  child: CustomPaint(
                    painter: DonutPainter(
                      slices: [
                        for (final s in widget.slices)
                          DonutSlice(color: s.color, amount: s.amount),
                      ],
                      grow: 1,
                      track: scheme.surfaceContainerHighest,
                      // Sin abrir queda igual que la dona de Inicio.
                      rotation: _angle.value * t,
                      emphasis: [for (var i = 0; i < count; i++) t * _glow(i)],
                    ),
                  ),
                ),
                // Marcador fijo, arriba.
                Positioned(
                  top: -plate.width * 0.02,
                  child: Opacity(
                    opacity: t,
                    child: Icon(
                      Icons.arrow_drop_down_rounded,
                      size: 48,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
                SizedBox.square(
                  dimension: rect.width * 0.62,
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: _info(context, slice, t),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _describe(WheelSlice s) =>
      '${s.label}, ${MoneyFormatter.format(s.amount)}, '
      '${s.percent} % del total';

  /// Resalte de la porción [i], de 0 a 1.
  double _glow(int i) => i == _selected
      ? _emphasis.value
      : i == _before
      ? 1 - _emphasis.value
      : 0;

  /// El centro: el total (como en Inicio) que se vuelve la categoría elegida.
  Widget _info(BuildContext context, WheelSlice slice, double t) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    if (t < 0.5) {
      return Opacity(
        opacity: 1 - 2 * t,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Gastos', style: text.labelMedium),
            Text(
              MoneyFormatter.format(widget.total),
              style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ],
        ),
      );
    }
    return Opacity(
      opacity: 2 * t - 1,
      child: AnimatedSwitcher(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 220),
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: ScaleTransition(
            scale: Tween(begin: 0.92, end: 1.0).animate(animation),
            child: child,
          ),
        ),
        child: Column(
          key: ValueKey(_selected),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (slice.emoji case final emoji?)
              EmojiIcon(emoji, size: 44)
            else
              Icon(Icons.category_outlined, size: 34, color: scheme.primary),
            const SizedBox(height: 4),
            Text(slice.label, style: text.titleMedium),
            Text(
              MoneyFormatter.format(slice.amount),
              key: const Key('wheel-amount'),
              style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
            ),
            Text(
              '${slice.percent} % de tus gastos',
              style: text.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}

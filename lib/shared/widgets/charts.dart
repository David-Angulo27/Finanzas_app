import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../core/money/money.dart';

// La dona de gastos, sin librerías (D43). Los gráficos de Informes están en
// `features/reports/presentation/report_charts.dart`.

/// Una porción de [DonutChart]: su color y su peso (monto exacto).
final class DonutSlice {
  const DonutSlice({required this.color, required this.amount});

  final Color color;
  final Money amount;
}

/// Dona de reparto con un texto en el centro. Solo dibuja: la leyenda con
/// nombres y porcentajes va aparte, en texto, para que el color nunca sea
/// la única pista. Entre porción y porción queda un hueco del color del
/// fondo. Crece al aparecer (sin animación si el sistema la quita).
class DonutChart extends StatelessWidget {
  const DonutChart({
    required this.slices,
    required this.center,
    required this.semanticsLabel,
    this.size = 148,
    super.key,
  });

  final List<DonutSlice> slices;
  final Widget center;
  final String semanticsLabel;
  final double size;

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: TweenAnimationBuilder<double>(
          tween: Tween(begin: still ? 1 : 0, end: 1),
          duration: still ? Duration.zero : const Duration(milliseconds: 600),
          curve: Curves.easeOutCubic,
          builder: (context, grow, child) => CustomPaint(
            painter: DonutPainter(
              slices: slices,
              grow: grow,
              track: scheme.surfaceContainerHighest,
            ),
            child: child,
          ),
          child: Center(
            child: Padding(
              padding: EdgeInsets.all(size * 0.17),
              child: FittedBox(fit: BoxFit.scaleDown, child: center),
            ),
          ),
        ),
      ),
    );
  }
}

/// Pinta la dona; lo comparten [DonutChart] y la ruleta de gastos.
class DonutPainter extends CustomPainter {
  DonutPainter({
    required this.slices,
    required this.grow,
    required this.track,
    this.rotation = 0,
    this.emphasis = const [],
  });

  final List<DonutSlice> slices;
  final double grow;
  final Color track;

  /// Giro en radianes (la ruleta de gastos).
  final double rotation;

  /// Resalte de cada porción, de 0 a 1: más gruesa (vacío = ninguna).
  final List<double> emphasis;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.13;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final total = slices.fold<int>(0, (s, e) => s + e.amount.minor);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    if (total <= 0) {
      canvas.drawArc(rect, 0, 2 * math.pi, false, base..color = track);
      return;
    }
    // Hueco de ~2 px en el borde exterior, como ángulo.
    final gap = slices.length > 1 ? 2 / (rect.width / 2) : 0.0;
    var start = -math.pi / 2 + rotation;
    final sweepAll = 2 * math.pi * grow;
    for (final (i, s) in slices.indexed) {
      final sweep = sweepAll * s.amount.minor / total;
      final visible = sweep - gap;
      if (visible > 0) {
        canvas.drawArc(
          rect,
          start + gap / 2,
          visible,
          false,
          base
            ..color = s.color
            ..strokeWidth =
                stroke * (1 + (emphasis.isEmpty ? 0 : 0.28 * emphasis[i])),
        );
      }
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(DonutPainter old) =>
      old.grow != grow ||
      old.track != track ||
      old.slices != slices ||
      old.rotation != rotation ||
      !listEquals(old.emphasis, emphasis);
}

import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../core/date_labels.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import '../../core/year_month.dart';

/// Gráficos propios, sin librerías (D43): barras por mes, línea por mes y
/// barras horizontales de reparto. Solo dibujan: los valores vienen ya
/// calculados del dominio. Los importes se dibujan como `double` solo para
/// ubicar las marcas; los textos usan siempre el `Money` exacto.

/// Una serie: nombre (leyenda), color y un valor por mes.
final class ChartSeries {
  const ChartSeries({
    required this.label,
    required this.color,
    required this.values,
  });

  final String label;
  final Color color;
  final List<Money> values;
}

/// Leyenda: muestra de color + nombre (el texto en tinta normal, nunca en el
/// color de la serie).
class ChartLegend extends StatelessWidget {
  const ChartLegend({required this.series, super.key});

  final List<ChartSeries> series;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 16,
    runSpacing: 4,
    children: [
      for (final s in series)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: s.color,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 6),
            Text(s.label, style: Theme.of(context).textTheme.bodySmall),
          ],
        ),
    ],
  );
}

/// Escala "redonda" del eje: 0, 500 mil, 1 M, 1,5 M…
final class _Scale {
  _Scale(double lo, double hi, {int ticks = 3}) {
    if (hi <= lo) hi = lo + 1;
    final raw = (hi - lo) / ticks;
    final magnitude = math.pow(10, (math.log(raw) / math.ln10).floor());
    final residual = raw / magnitude;
    final nice = residual <= 1
        ? 1
        : residual <= 2
        ? 2
        : residual <= 2.5
        ? 2.5
        : residual <= 5
        ? 5
        : 10;
    step = nice * magnitude.toDouble();
    min = (lo / step).floor() * step;
    max = (hi / step).ceil() * step;
  }

  late final double step;
  late final double min;
  late final double max;

  Iterable<double> get ticks sync* {
    for (var v = min; v <= max + step / 2; v += step) {
      yield v;
    }
  }

  double y(double value, Rect plot) =>
      plot.bottom - (value - min) / (max - min) * plot.height;
}

TextPainter _text(String text, TextStyle style) => TextPainter(
  text: TextSpan(text: text, style: style),
  textDirection: TextDirection.ltr,
)..layout();

/// Etiquetas de meses que caben: todas hasta 6, luego una de cada 2 o 3.
bool _showMonthLabel(int index, int count) {
  final every = count <= 6 ? 1 : (count <= 12 ? 2 : 3);
  return (count - 1 - index) % every == 0;
}

String _monthLabel(List<YearMonth> months, int i) {
  final m = months[i];
  // El año se muestra en enero y si el período cruza de año al inicio.
  final withYear =
      m.month == 1 || (i == 0 && months.last.year != months.first.year);
  return DateLabels.monthShort(m, withYear: withYear);
}

/// Base común: ejes, rejilla tenue y selección por toque.
abstract class _MonthChart extends StatelessWidget {
  const _MonthChart({
    required this.months,
    required this.semanticsLabel,
    this.selected,
    this.onSelect,
    this.height = 180,
    super.key,
  });

  final List<YearMonth> months;
  final int? selected;
  final ValueChanged<int>? onSelect;
  final double height;

  /// Descripción para lectores de pantalla (los datos exactos están en la
  /// tabla o el detalle bajo el gráfico).
  final String semanticsLabel;

  /// [grow] va de 0 a 1 mientras las marcas crecen desde cero.
  CustomPainter painter(BuildContext context, double grow);

  /// Identifica los datos: si cambian (otro período), el gráfico vuelve a
  /// crecer; tocar un mes no lo anima.
  Object get dataKey;

  @override
  Widget build(BuildContext context) => Semantics(
    label: semanticsLabel,
    excludeSemantics: true,
    child: LayoutBuilder(
      builder: (context, constraints) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: onSelect == null || months.isEmpty
            ? null
            : (details) {
                const plotLeft = _ChartGeometry.leftGutter;
                final width = constraints.maxWidth - plotLeft;
                final slot = width / months.length;
                final i = ((details.localPosition.dx - plotLeft) / slot)
                    .floor()
                    .clamp(0, months.length - 1);
                onSelect!(i);
              },
        child: TweenAnimationBuilder<double>(
          key: ValueKey(dataKey),
          tween: Tween(begin: 0, end: 1),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 500),
          curve: Curves.easeOutCubic,
          builder: (context, grow, _) => CustomPaint(
            size: Size(constraints.maxWidth, height),
            painter: painter(context, grow),
          ),
        ),
      ),
    ),
  );
}

abstract final class _ChartGeometry {
  static const leftGutter = 52.0;
  static const bottomGutter = 22.0;
  static const topGutter = 8.0;

  static Rect plot(Size size) => Rect.fromLTRB(
    leftGutter,
    topGutter,
    size.width,
    size.height - bottomGutter,
  );
}

final class _ChartStyle {
  _ChartStyle(BuildContext context)
    : grid = Theme.of(context).colorScheme.outlineVariant,
      label = Theme.of(context).textTheme.labelSmall!
          .copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      highlight = Theme.of(context).colorScheme.onSurface
          .withValues(alpha: 0.06),
      surface = Theme.of(context).colorScheme.surface;

  final Color grid;
  final TextStyle label;
  final Color highlight;
  final Color surface;
}

void _paintAxes(
  Canvas canvas,
  Size size,
  _Scale scale,
  List<YearMonth> months,
  _ChartStyle style,
  String currencyCode,
) {
  final plot = _ChartGeometry.plot(size);
  final gridPaint = Paint()
    ..color = style.grid
    ..strokeWidth = 1;
  for (final v in scale.ticks) {
    final y = scale.y(v, plot);
    canvas.drawLine(Offset(plot.left, y), Offset(plot.right, y), gridPaint);
    final label = _text(
      MoneyFormatter.compact(Money(v.round(), currencyCode)),
      style.label,
    );
    label.paint(
      canvas,
      Offset(plot.left - label.width - 6, y - label.height / 2),
    );
  }
  final slot = plot.width / months.length;
  for (var i = 0; i < months.length; i++) {
    if (!_showMonthLabel(i, months.length)) continue;
    final label = _text(_monthLabel(months, i), style.label);
    final x = plot.left + slot * (i + 0.5) - label.width / 2;
    label.paint(
      canvas,
      Offset(x.clamp(plot.left, plot.right - label.width), plot.bottom + 4),
    );
  }
}

/// Barras agrupadas por mes (una o dos series). Tocar un mes lo selecciona.
class MonthBarChart extends _MonthChart {
  const MonthBarChart({
    required super.months,
    required this.series,
    required super.semanticsLabel,
    super.selected,
    super.onSelect,
    super.height,
    super.key,
  });

  final List<ChartSeries> series;

  @override
  Object get dataKey => Object.hashAll([
    ...months,
    for (final s in series) ...s.values.map((v) => v.minor),
  ]);

  @override
  CustomPainter painter(BuildContext context, double grow) =>
      _BarPainter(months, series, selected, _ChartStyle(context), grow);
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.months, this.series, this.selected, this.style, this.grow);

  final List<YearMonth> months;
  final List<ChartSeries> series;
  final int? selected;
  final _ChartStyle style;
  final double grow;

  @override
  void paint(Canvas canvas, Size size) {
    if (months.isEmpty || series.isEmpty) return;
    final code = series.first.values.first.currencyCode;
    final values = [
      for (final s in series)
        for (final v in s.values) v.minor.toDouble(),
    ];
    final scale = _Scale(
      math.min(0, values.reduce(math.min)),
      math.max(0, values.reduce(math.max)),
    );
    final plot = _ChartGeometry.plot(size);
    final slot = plot.width / months.length;
    if (selected case final i?) {
      canvas.drawRect(
        Rect.fromLTWH(plot.left + slot * i, plot.top, slot, plot.height),
        Paint()..color = style.highlight,
      );
    }
    _paintAxes(canvas, size, scale, months, style, code);

    // Barras finas, separadas 2 px, con el extremo de datos redondeado.
    const gap = 2.0;
    final n = series.length;
    final barWidth = math.min(18, (slot * 0.7 - gap * (n - 1)) / n);
    final groupWidth = barWidth * n + gap * (n - 1);
    final zeroY = scale.y(0, plot);
    for (var i = 0; i < months.length; i++) {
      var x = plot.left + slot * i + (slot - groupWidth) / 2;
      for (final s in series) {
        final full = scale.y(s.values[i].minor.toDouble(), plot);
        final y = zeroY + (full - zeroY) * grow;
        if ((y - zeroY).abs() >= 0.5) {
          final top = math.min(y, zeroY);
          final bottom = math.max(y, zeroY);
          final up = y < zeroY;
          canvas.drawRRect(
            RRect.fromRectAndCorners(
              Rect.fromLTRB(x, top, x + barWidth, bottom),
              topLeft: up ? const Radius.circular(4) : Radius.zero,
              topRight: up ? const Radius.circular(4) : Radius.zero,
              bottomLeft: up ? Radius.zero : const Radius.circular(4),
              bottomRight: up ? Radius.zero : const Radius.circular(4),
            ),
            Paint()..color = s.color,
          );
        }
        x += barWidth + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.months != months ||
      old.series != series ||
      old.selected != selected ||
      old.grow != grow;
}

/// Línea de una serie por mes (evolución de saldo o deuda).
class MonthLineChart extends _MonthChart {
  const MonthLineChart({
    required super.months,
    required this.values,
    required this.color,
    required super.semanticsLabel,
    super.selected,
    super.onSelect,
    super.height,
    super.key,
  });

  final List<Money> values;
  final Color color;

  @override
  Object get dataKey =>
      Object.hashAll([...months, ...values.map((v) => v.minor)]);

  @override
  CustomPainter painter(BuildContext context, double grow) =>
      _LinePainter(months, values, color, selected, _ChartStyle(context), grow);
}

class _LinePainter extends CustomPainter {
  _LinePainter(
    this.months,
    this.values,
    this.color,
    this.selected,
    this.style,
    this.grow,
  );

  final List<YearMonth> months;
  final List<Money> values;
  final Color color;
  final int? selected;
  final _ChartStyle style;
  final double grow;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final raw = [for (final v in values) v.minor.toDouble()];
    final scale = _Scale(
      math.min(0, raw.reduce(math.min)),
      math.max(0, raw.reduce(math.max)),
    );
    final plot = _ChartGeometry.plot(size);
    _paintAxes(canvas, size, scale, months, style, values.first.currencyCode);
    final slot = plot.width / months.length;
    final zeroY = scale.y(0, plot);
    final points = [
      for (var i = 0; i < raw.length; i++)
        Offset(
          plot.left + slot * (i + 0.5),
          zeroY + (scale.y(raw[i], plot) - zeroY) * grow,
        ),
    ];
    if (selected case final i?) {
      canvas.drawLine(
        Offset(points[i].dx, plot.top),
        Offset(points[i].dx, plot.bottom),
        Paint()
          ..color = style.grid
          ..strokeWidth = 1,
      );
    }
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
    // Marcador del mes elegido (o del último): anillo del color de fondo.
    final mark = points[selected ?? points.length - 1];
    canvas
      ..drawCircle(mark, 6, Paint()..color = style.surface)
      ..drawCircle(mark, 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.months != months ||
      old.values != values ||
      old.color != color ||
      old.selected != selected ||
      old.grow != grow;
}

/// Una fila de [ShareBars].
typedef ShareRow = ({String label, Money amount, int percent});

/// Reparto en barras horizontales: nombre, importe exacto y porcentaje en
/// texto, y una barra proporcional al mayor, en tonos del mismo color. Se
/// lee sin depender del color.
class ShareBars extends StatelessWidget {
  const ShareBars({required this.rows, required this.color, super.key});

  final List<ShareRow> rows;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final max = rows.isEmpty ? 0 : rows.first.amount.minor;
    return Column(
      children: [
        for (final (i, r) in rows.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        r.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      MoneyFormatter.format(r.amount),
                      style: theme.textTheme.titleSmall,
                    ),
                    SizedBox(
                      width: 44,
                      child: Text(
                        '${r.percent} %',
                        textAlign: TextAlign.end,
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                LayoutBuilder(
                  builder: (context, c) => Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      height: 6,
                      width: max == 0
                          ? 0
                          : math.max(2, c.maxWidth * r.amount.minor / max),
                      decoration: BoxDecoration(
                        color: Color.lerp(
                          color,
                          theme.colorScheme.surface,
                          rows.length < 2 ? 0 : 0.4 * i / (rows.length - 1),
                        ),
                        borderRadius: const BorderRadius.all(
                          Radius.circular(4),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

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

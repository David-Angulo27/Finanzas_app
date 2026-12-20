import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_typography.dart';
import '../../../app/theme/report_chart_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/year_month.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/large_text.dart';

/// Gráficos de Informes, propios y sin librerías (D43; aspecto, D80): barras
/// por mes, línea por mes y barras horizontales de reparto. Solo dibujan: los
/// valores vienen ya calculados del dominio. Los importes se usan como
/// `double` solo para ubicar las marcas; los textos salen siempre del `Money`
/// exacto.

Duration _entrance(BuildContext context) =>
    MediaQuery.disableAnimationsOf(context)
    ? Duration.zero
    : const Duration(milliseconds: 600);

/// Una serie: nombre (leyenda), color y un valor por mes.
final class ChartSeries {
  const ChartSeries({
    required this.label,
    required this.tone,
    required this.values,
  });

  final String label;
  final ReportTone tone;
  final List<Money> values;
}

/// Leyenda: muestra de color + nombre (el texto, nunca en el color de la
/// serie).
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
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [s.tone.start, s.tone.end],
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text(s.label, style: Theme.of(context).textTheme.labelMedium),
          ],
        ),
    ],
  );
}

/// Escala "redonda" del eje: 0, 500 mil, 1 M, 1,5 M…
final class ChartScale {
  ChartScale(Iterable<Money> values, {int ticks = 3}) {
    final raw = [0.0, for (final v in values) v.minor.toDouble()];
    final lo = raw.reduce(math.min);
    var hi = raw.reduce(math.max);
    empty = hi <= lo;
    if (empty) hi = lo + 1;
    final rough = (hi - lo) / ticks;
    final magnitude = math.pow(10, (math.log(rough) / math.ln10).floor());
    final residual = rough / magnitude;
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

  /// Todo en cero: el eje solo dice "$0".
  late final bool empty;
  late final double step;
  late final double min;
  late final double max;

  Iterable<double> get ticks sync* {
    if (empty) {
      yield 0;
      return;
    }
    for (var v = min; v <= max + step / 2; v += step) {
      yield v;
    }
  }

  /// Parte de la altura que queda libre sobre el mayor valor (0 a 1).
  double headroom(Iterable<Money> values) =>
      (max - values.map((v) => v.minor).reduce(math.max)) / (max - min);

  double y(double value, Rect plot) =>
      plot.bottom - (value - min) / (max - min) * plot.height;
}

TextPainter _text(String text, TextStyle style) => TextPainter(
  text: TextSpan(text: text, style: style),
  textAlign: TextAlign.center,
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

/// Lo común de los gráficos por mes: escala, textos, colores y medidas.
final class ChartFrame {
  ChartFrame(
    BuildContext context, {
    required this.months,
    required this.scale,
    required String currencyCode,
    required this.topGutter,
    this.selected,
  }) : colors = ReportChartColors.of(context),
       text = Theme.of(context).textTheme.labelSmall!
           .copyWith(fontSize: 10, fontFeatures: AppTypography.tabular),
       soft = Theme.of(context).colorScheme.onSurfaceVariant,
       strong = Theme.of(context).colorScheme.onSurface {
    ticks = [
      for (final v in scale.ticks)
        (
          v,
          _text(
            MoneyFormatter.compact(Money(v.round(), currencyCode)),
            text.copyWith(color: soft, fontWeight: FontWeight.w500),
          ),
        ),
    ];
    gutter = ticks.map((t) => t.$2.width).reduce(math.max) + 10;
  }

  final List<YearMonth> months;
  final ChartScale scale;
  final int? selected;
  final double topGutter;
  final ReportChartColors colors;
  final TextStyle text;
  final Color soft;
  final Color strong;
  late final List<(double, TextPainter)> ticks;

  /// Ancho de las cifras del eje.
  late final double gutter;

  static const _bottomGutter = 26.0;

  Rect plot(Size size) =>
      Rect.fromLTRB(gutter, topGutter, size.width, size.height - _bottomGutter);

  int monthAt(double x, double width) =>
      ((x - gutter) / ((width - gutter) / months.length)).floor().clamp(
        0,
        months.length - 1,
      );

  /// Guías horizontales punteadas, muy claras, y los meses. El elegido va en
  /// una pastilla.
  void paintAxes(Canvas canvas, Size size) {
    final area = plot(size);
    final line = Paint()
      ..color = colors.grid
      ..strokeWidth = 1
      ..strokeCap = StrokeCap.round;
    for (final (value, label) in ticks) {
      final y = scale.y(value, area);
      for (var x = area.left; x < area.right; x += 7) {
        canvas.drawLine(
          Offset(x, y),
          Offset(math.min(x + 3, area.right), y),
          line,
        );
      }
      label.paint(
        canvas,
        Offset(area.left - label.width - 8, y - label.height / 2),
      );
    }
    final slot = area.width / months.length;
    for (var i = 0; i < months.length; i++) {
      final active = i == selected;
      // Con muchos meses, el elegido se queda con el lugar de sus vecinos.
      final crowded =
          months.length > 6 && selected != null && (i - selected!).abs() == 1;
      if (!active && (crowded || !_showMonthLabel(i, months.length))) continue;
      final label = _text(
        _monthLabel(months, i),
        text.copyWith(
          color: active ? strong : soft,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        ),
      );
      final pad = active ? 7.0 : 0.0;
      final left = area.left + pad;
      final x = (area.left + slot * (i + 0.5) - label.width / 2)
          .clamp(left, math.max(left, size.width - label.width - pad))
          .toDouble();
      final y = area.bottom + 8;
      if (active) {
        canvas.drawRRect(
          RRect.fromLTRBR(
            x - pad,
            y - 3,
            x + label.width + pad,
            y + label.height + 3,
            const Radius.circular(20),
          ),
          Paint()..color = colors.empty,
        );
      }
      label.paint(canvas, Offset(x, y));
    }
  }
}

/// Base común: tocar un mes lo elige, y las marcas crecen al entrar.
abstract class _MonthChart extends StatelessWidget {
  const _MonthChart({
    required this.months,
    required this.semanticsLabel,
    required this.height,
    this.selected,
    this.onSelect,
    super.key,
  });

  final List<YearMonth> months;
  final int? selected;
  final ValueChanged<int>? onSelect;
  final double height;

  /// Descripción para lectores de pantalla (los datos exactos están en la
  /// tabla o el detalle bajo el gráfico).
  final String semanticsLabel;

  ChartFrame frame(BuildContext context);

  /// [grow] va de 0 a 1 mientras las marcas crecen desde cero.
  CustomPainter painter(ChartFrame frame, double grow);

  /// Identifica los datos: si cambian (otro período), el gráfico vuelve a
  /// crecer; tocar un mes no lo anima.
  Object get dataKey;

  @override
  Widget build(BuildContext context) {
    if (months.isEmpty) return const SizedBox.shrink();
    final frame = this.frame(context);
    return Semantics(
      label: semanticsLabel,
      excludeSemantics: true,
      child: LayoutBuilder(
        builder: (context, constraints) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: onSelect == null
              ? null
              : (details) => onSelect!(
                  frame.monthAt(details.localPosition.dx, constraints.maxWidth),
                ),
          child: TweenAnimationBuilder<double>(
            key: ValueKey(dataKey),
            tween: Tween(begin: 0, end: 1),
            duration: _entrance(context),
            curve: Curves.easeOutCubic,
            builder: (context, grow, _) => CustomPaint(
              size: Size(constraints.maxWidth, height),
              painter: painter(frame, grow),
            ),
          ),
        ),
      ),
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
    super.height = 248,
    super.key,
  });

  final List<ChartSeries> series;

  @override
  Object get dataKey => Object.hashAll([
    ...months,
    for (final s in series) ...s.values.map((v) => v.minor),
  ]);

  @override
  ChartFrame frame(BuildContext context) => ChartFrame(
    context,
    months: months,
    scale: ChartScale([for (final s in series) ...s.values]),
    currencyCode: series.first.values.first.currencyCode,
    selected: selected,
    topGutter: 30,
  );

  @override
  CustomPainter painter(ChartFrame frame, double grow) =>
      _BarPainter(frame, series, grow);
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.frame, this.series, this.grow);

  final ChartFrame frame;
  final List<ChartSeries> series;
  final double grow;

  /// Parte del espacio de cada mes que ocupan sus barras.
  static const _share = 0.68;
  static const _gap = 2.0;
  static const _maxBar = 40.0;

  /// Alto de la barra gris de un mes sin datos.
  static const _emptyHeight = 22.0;

  /// Alto mínimo de un valor muy pequeño, para que se vea.
  static const _minHeight = 5.0;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = frame.plot(size);
    frame.paintAxes(canvas, size);
    final slot = plot.width / frame.months.length;
    final n = series.length;
    final width = math.min(_maxBar, (slot * _share - _gap * (n - 1)) / n);
    final group = width * n + _gap * (n - 1);
    final zero = frame.scale.y(0, plot);

    // Las barras completas: con ellas se ubican las cifras.
    Rect barOf(int month, int j) {
      final value = series[j].values[month];
      final x =
          plot.left + slot * month + (slot - group) / 2 + j * (width + _gap);
      final y = frame.scale.y(value.minor.toDouble(), plot);
      final (top, bottom) = value.isZero
          ? (zero - _emptyHeight, zero)
          : value.isNegative
          ? (zero, math.max(y, zero + _minHeight))
          : (math.min(y, zero - _minHeight), zero);
      return Rect.fromLTRB(x, top, x + width, bottom);
    }

    final bars = [
      for (var i = 0; i < frame.months.length; i++)
        [for (var j = 0; j < n; j++) barOf(i, j)],
    ];
    for (final (i, month) in bars.indexed) {
      for (final (j, s) in series.indexed) {
        _bar(canvas, month[j], s.values[i], s.tone);
      }
    }
    _values(canvas, size, bars);
  }

  void _bar(Canvas canvas, Rect full, Money value, ReportTone tone) {
    final down = value.isNegative;
    final height = full.height * grow;
    if (height < 0.5) return;
    final rect = down
        ? Rect.fromLTWH(full.left, full.top, full.width, height)
        : Rect.fromLTWH(full.left, full.bottom - height, full.width, height);
    final radius = Radius.circular(
      math.min(14, math.min(full.width / 2, height)),
    );
    final paint = Paint();
    if (value.isZero) {
      paint.color = frame.colors.empty;
    } else {
      // El 15 % junto al eje, en el tono pastel.
      paint.shader = LinearGradient(
        begin: down ? Alignment.bottomCenter : Alignment.topCenter,
        end: down ? Alignment.topCenter : Alignment.bottomCenter,
        colors: [tone.start, tone.end, tone.soft, tone.soft],
        stops: const [0, 0.85, 0.85, 1],
      ).createShader(rect);
    }
    canvas.drawRRect(_rounded(rect, radius, down: down), paint);
  }

  /// La cifra encima de cada barra. Si no caben todas en un renglón, van en
  /// dos ("$400" sobre "mil"). Con muchos meses, solo las del mes elegido: el
  /// valor exacto está debajo del gráfico al tocar cada mes.
  void _values(Canvas canvas, Size size, List<List<Rect>> bars) {
    final opacity = ((grow - 0.5) * 2).clamp(0.0, 1.0);
    if (opacity == 0) return;
    final one = _place(size, bars, opacity, stacked: false);
    final labels = one.missing == 0
        ? one
        : bars.length > 6
        ? _place(size, bars, opacity, stacked: false, onlyActive: true)
        : [
            one,
            _place(size, bars, opacity, stacked: true),
          ].reduce((a, b) => b.missing < a.missing ? b : a);
    for (final (label, at) in labels.placed) {
      label.paint(canvas, at);
    }
  }

  ({List<(TextPainter, Offset)> placed, int missing}) _place(
    Size size,
    List<List<Rect>> bars,
    double opacity, {
    required bool stacked,
    bool onlyActive = false,
  }) {
    final active = frame.selected ?? bars.length - 1;
    final placed = <(TextPainter, Offset)>[];
    final taken = <Rect>[];
    var missing = 0;
    // Primero el mes elegido; luego, del más reciente al más antiguo.
    for (final i in [
      active,
      if (!onlyActive)
        for (var i = bars.length - 1; i >= 0; i--)
          if (i != active) i,
    ]) {
      for (final (j, s) in series.indexed) {
        final value = s.values[i];
        if (value.isZero) continue;
        final bar = bars[i][j];
        final text = MoneyFormatter.compact(value);
        final label = _text(
          stacked ? text.replaceFirst(RegExp(r'\s'), '\n') : text,
          frame.text.copyWith(
            color: s.tone.text.withValues(alpha: opacity),
            fontWeight: FontWeight.w600,
            height: 1.15,
          ),
        );
        final box = label.size;
        final centered = bar.center.dx - box.width / 2;
        // Hacia afuera de su pareja.
        final outward = series.length < 2
            ? centered
            : j == 0
            ? bar.right - box.width
            : bar.left;
        final down = value.isNegative;
        final line = down ? bar.bottom + 3 : bar.top - box.height - 3;
        Rect? spot;
        // Si choca con otra, se corre un poco o sube un renglón; la del mes
        // elegido, lo que haga falta.
        final steps = i == active
            ? size.height ~/ 4
            : stacked
            ? box.height ~/ 2
            : 1;
        for (var step = 0; step < steps && spot == null; step++) {
          final y = line + (down ? 1 : -1) * 4.0 * step;
          if (step > 0 && (y < 0 || y + box.height > size.height)) break;
          // En dos renglones, cada cifra hacia su lado: así caben las dos.
          for (final left
              in stacked
                  ? [
                      for (final nudge in const [0, -2, 2, -4, 4])
                        outward + nudge,
                      centered,
                    ]
                  : [centered, outward]) {
            final room = math.max(0.0, size.width - box.width);
            final rect =
                Offset(left.clamp(0.0, room).toDouble(), math.max(0, y)) & box;
            final free =
                !taken.any((p) => p.inflate(1).overlaps(rect)) &&
                !bars.any((m) => m.any((b) => b != bar && b.overlaps(rect)));
            if (free) spot ??= rect;
          }
        }
        if (spot == null) {
          missing++;
        } else {
          taken.add(spot);
          placed.add((label, spot.topLeft));
        }
      }
    }
    return (placed: placed, missing: missing);
  }

  @override
  bool shouldRepaint(_BarPainter old) =>
      old.frame != frame || old.series != series || old.grow != grow;
}

/// Redondeada por el lado del valor y recta junto al eje.
RRect _rounded(Rect rect, Radius radius, {required bool down}) => down
    ? RRect.fromRectAndCorners(rect, bottomLeft: radius, bottomRight: radius)
    : RRect.fromRectAndCorners(rect, topLeft: radius, topRight: radius);

/// Línea de una serie por mes (evolución de saldo o deuda), con el valor del
/// mes elegido (o del último) en una píldora.
class MonthLineChart extends _MonthChart {
  const MonthLineChart({
    required super.months,
    required this.values,
    required this.tone,
    required super.semanticsLabel,
    super.selected,
    super.onSelect,
    super.height = 220,
    super.key,
  });

  final List<Money> values;
  final ReportTone tone;

  @override
  Object get dataKey =>
      Object.hashAll([...months, ...values.map((v) => v.minor)]);

  @override
  ChartFrame frame(BuildContext context) {
    final scale = ChartScale(values);
    return ChartFrame(
      context,
      months: months,
      scale: scale,
      currencyCode: values.first.currencyCode,
      selected: selected,
      // Sitio para la píldora, solo lo que falte sobre el valor más alto.
      topGutter: math.max(10, 40 - scale.headroom(values) * (height - 80)),
    );
  }

  @override
  CustomPainter painter(ChartFrame frame, double grow) =>
      _LinePainter(frame, values, tone, grow);
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.frame, this.values, this.tone, this.grow);

  final ChartFrame frame;
  final List<Money> values;
  final ReportTone tone;
  final double grow;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = frame.plot(size);
    frame.paintAxes(canvas, size);
    final slot = plot.width / values.length;
    final zero = frame.scale.y(0, plot);
    List<Offset> at(double grow) => [
      for (final (i, v) in values.indexed)
        Offset(
          plot.left + slot * (i + 0.5),
          zero + (frame.scale.y(v.minor.toDouble(), plot) - zero) * grow,
        ),
    ];
    final points = at(grow);

    if (points.length == 1) {
      _column(canvas, points.single, zero, math.min(72, slot * 0.6));
    } else {
      final line = _curve(points);
      final area = Path.from(line)
        ..lineTo(points.last.dx, zero)
        ..lineTo(points.first.dx, zero)
        ..close();
      // El color se desvanece hacia el eje, por encima y por debajo de él.
      for (final edge in [
        points.map((p) => p.dy).reduce(math.min),
        points.map((p) => p.dy).reduce(math.max),
      ]) {
        final above = edge < zero;
        if ((zero - edge).abs() < 1) continue;
        canvas
          ..save()
          ..clipRect(
            above
                ? Rect.fromLTRB(0, 0, size.width, zero)
                : Rect.fromLTRB(0, zero, size.width, size.height),
          )
          ..drawPath(area, Paint()..shader = _fade(edge, zero))
          ..restore();
        // Con todos los valores del mismo lado, basta una vez.
        if (frame.scale.min >= 0 || frame.scale.max <= 0) break;
      }
      canvas.drawPath(
        line,
        Paint()
          ..color = tone.end
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.5
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }
    final i = frame.selected ?? points.length - 1;
    _mark(canvas, size, points[i], values[i], settled: at(1), index: i);
  }

  /// Del 34 % junto al valor a nada en el eje.
  Shader _fade(double value, double zero) =>
      LinearGradient(
        begin: value < zero ? Alignment.topCenter : Alignment.bottomCenter,
        end: value < zero ? Alignment.bottomCenter : Alignment.topCenter,
        colors: [
          tone.end.withValues(alpha: 0.34),
          tone.end.withValues(alpha: 0),
        ],
      ).createShader(
        Rect.fromLTRB(0, math.min(value, zero), 1, math.max(value, zero)),
      );

  /// Con un solo mes no hay línea: una columna suave bajo el punto.
  void _column(Canvas canvas, Offset point, double zero, double width) {
    if ((zero - point.dy).abs() < 1) return;
    final rect = Rect.fromLTRB(
      point.dx - width / 2,
      math.min(point.dy, zero),
      point.dx + width / 2,
      math.max(point.dy, zero),
    );
    canvas.drawRRect(
      _rounded(rect, const Radius.circular(16), down: point.dy > zero),
      Paint()..shader = _fade(point.dy, zero),
    );
  }

  /// Curva suave que pasa por todos los puntos sin pasarse de ellos (cúbica
  /// monótona): nunca dibuja un saldo mayor o menor que los reales.
  static Path _curve(List<Offset> p) {
    final last = p.length - 1;
    final slopes = [
      for (var i = 0; i < last; i++)
        (p[i + 1].dy - p[i].dy) / (p[i + 1].dx - p[i].dx),
    ];
    final tangents = [
      slopes.first,
      for (var i = 1; i < last; i++)
        slopes[i - 1] * slopes[i] <= 0
            ? 0.0
            : 2 * slopes[i - 1] * slopes[i] / (slopes[i - 1] + slopes[i]),
      slopes.last,
    ];
    final path = Path()..moveTo(p.first.dx, p.first.dy);
    for (var i = 0; i < last; i++) {
      final third = (p[i + 1].dx - p[i].dx) / 3;
      path.cubicTo(
        p[i].dx + third,
        p[i].dy + third * tangents[i],
        p[i + 1].dx - third,
        p[i + 1].dy - third * tangents[i + 1],
        p[i + 1].dx,
        p[i + 1].dy,
      );
    }
    return path;
  }

  /// Punto grande con borde del color de la tarjeta y su valor al lado.
  /// [settled] son los puntos ya en su sitio: con ellos se ubica la píldora,
  /// para que no salte mientras la línea crece.
  void _mark(
    Canvas canvas,
    Size size,
    Offset point,
    Money value, {
    required List<Offset> settled,
    required int index,
  }) {
    canvas
      ..drawCircle(
        point.translate(0, 1),
        9,
        Paint()
          ..color = tone.end.withValues(alpha: 0.3)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
      )
      ..drawCircle(point, 8, Paint()..color = frame.colors.card)
      ..drawCircle(point, 5, Paint()..color = tone.end);
    final label = _text(
      MoneyFormatter.format(value),
      frame.text.copyWith(
        fontSize: 11.5,
        color: tone.onSoft,
        fontWeight: FontWeight.w700,
      ),
    );
    const pad = Offset(9, 4);
    final box = Size(label.width + pad.dx * 2, label.height + pad.dy * 2);
    final left = (point.dx - box.width / 2)
        .clamp(0.0, math.max(0.0, size.width - box.width))
        .toDouble();
    final home = settled[index].dy;
    final top = _pillTop(left, home, box, settled, frame.plot(size).bottom);
    final pill = Offset(left, math.max(0, top + (point.dy - home))) & box;
    canvas.drawRRect(
      RRect.fromRectAndRadius(pill, Radius.circular(box.height / 2)),
      Paint()..color = tone.soft,
    );
    label.paint(canvas, pill.topLeft + pad);
  }

  /// Encima del punto; si ahí taparía la línea, debajo, o más arriba.
  double _pillTop(
    double left,
    double point,
    Size box,
    List<Offset> points,
    double bottom,
  ) {
    final above = math.max(0.0, point - 13 - box.height);
    if (points.length < 2) return above;
    final trace = [
      for (final m in _curve(points).computeMetrics())
        for (var d = 0.0; d <= m.length; d += 3)
          m.getTangentForOffset(d)!.position,
    ];
    final below = point + 13;
    for (final top in [
      above,
      if (below + box.height <= bottom) below,
      for (var y = above - 4; y >= 0; y -= 4) y,
    ]) {
      final area = (Offset(left, top) & box).inflate(3);
      if (!trace.any(area.contains)) return top;
    }
    return above;
  }

  @override
  bool shouldRepaint(_LinePainter old) =>
      old.frame != frame ||
      old.values != values ||
      old.tone != tone ||
      old.grow != grow;
}

/// Barra de avance gruesa y redondeada, con degradado, sobre un riel gris.
/// [value] va de 0 a 1; un valor muy bajo se ve como una píldora pequeña.
class ReportBar extends StatelessWidget {
  const ReportBar({required this.value, required this.tone, super.key});

  final double value;
  final ReportTone tone;

  static const height = 13.0;
  static const _minWidth = 8.0;

  @override
  Widget build(BuildContext context) {
    const radius = BorderRadius.all(Radius.circular(height / 2));
    return Container(
      height: height,
      width: double.infinity,
      decoration: BoxDecoration(
        color: ReportChartColors.of(context).empty,
        borderRadius: radius,
      ),
      child: LayoutBuilder(
        builder: (context, c) => TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: value.clamp(0.0, 1.0)),
          duration: _entrance(context),
          curve: Curves.easeOutCubic,
          builder: (context, v, _) => Align(
            alignment: Alignment.centerLeft,
            child: Container(
              width: value <= 0 ? 0 : math.max(_minWidth, c.maxWidth * v),
              decoration: BoxDecoration(
                borderRadius: radius,
                gradient: LinearGradient(colors: [tone.start, tone.end]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Una fila de [ShareBars].
typedef ShareRow = ({String label, Money amount, int percent});

/// Reparto en barras horizontales: nombre, importe exacto y porcentaje en
/// texto, y una barra cuyo riel es el total. Se lee sin depender del color.
class ShareBars extends StatelessWidget {
  const ShareBars({required this.rows, required this.tone, super.key});

  final List<ShareRow> rows;
  final ReportTone tone;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = context.largeText;
    Widget amount(ShareRow r) => Text(
      MoneyFormatter.format(r.amount),
      style: theme.textTheme.titleSmall?.copyWith(
        fontFeatures: AppTypography.tabular,
      ),
    );
    Widget percent(ShareRow r) => Text(
      '${r.percent} %',
      textAlign: TextAlign.end,
      style: theme.textTheme.labelLarge?.copyWith(
        color: tone.text,
        fontFeatures: AppTypography.tabular,
      ),
    );
    return Column(
      children: [
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (large) ...[
                  EmojiText(r.label),
                  Wrap(spacing: 8, children: [amount(r), percent(r)]),
                ] else
                  Row(
                    children: [
                      Expanded(
                        child: EmojiText(
                          r.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      amount(r),
                      Container(
                        constraints: const BoxConstraints(minWidth: 48),
                        padding: const EdgeInsets.only(left: 8),
                        child: percent(r),
                      ),
                    ],
                  ),
                const SizedBox(height: 6),
                // Al pasar de gastos a ingresos, la barra vuelve a crecer.
                ReportBar(
                  key: ValueKey(tone),
                  value: r.percent / 100,
                  tone: tone,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

import 'package:material_ui/material_ui.dart';

/// Flecha de tendencia de fondo en la tarjeta del saldo (D62): se dibuja de
/// izquierda a derecha según [progress] (0 → 1) y al final abre la punta.
class TrendArrowPainter extends CustomPainter {
  TrendArrowPainter({required this.progress, required this.color})
    : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  /// Tramo final del movimiento en que aparece la punta.
  static const _headFrom = 0.82;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0 || size.isEmpty) return;
    Offset at(double x, double y) => Offset(size.width * x, size.height * y);
    final tip = at(0.92, 0.2);
    final line = Path()
      ..addPolygon([at(0.3, 0.88), at(0.5, 0.62), at(0.64, 0.74), tip], false);
    final metric = line.computeMetrics().first;
    // Línea y punta en un solo trazo: si se pintaran aparte, al ser
    // translúcidas se vería más claro donde se cruzan.
    final path = metric.extractPath(
      0,
      metric.length * (t / 0.9).clamp(0.0, 1.0),
    );
    if (t > _headFrom) {
      final open = (t - _headFrom) / (1 - _headFrom);
      final arm = size.width * 0.1 * open;
      path.addPolygon([
        Offset(tip.dx - arm * 1.1, tip.dy + arm * 0.1),
        tip,
        Offset(tip.dx + arm * 0.1, tip.dy + arm * 1.1),
      ], false);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = size.width * 0.035
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(TrendArrowPainter old) =>
      old.color != color || old.progress != progress;
}

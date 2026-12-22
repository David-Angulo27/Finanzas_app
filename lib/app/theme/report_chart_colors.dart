import 'package:material_ui/material_ui.dart';

import 'palette.dart';

/// Un color de los gráficos: su degradado, su pastel y sus textos.
@immutable
final class ReportTone {
  const ReportTone({
    required this.start,
    required this.end,
    required this.soft,
    required this.text,
    required this.onSoft,
  });

  /// Degradado, de claro a intenso.
  final Color start;
  final Color end;

  /// Pastel: la base de las barras y el fondo de las píldoras.
  final Color soft;

  /// Cifras junto a las barras y dentro de las píldoras.
  final Color text;

  /// Texto que hay que leer sí o sí sobre [soft] (el selector y el valor del
  /// mes elegido): al menos 4,5:1.
  final Color onSoft;
}

/// Colores de los gráficos de Informes (D80), elegidos por el usuario. Solo
/// para Informes y los presupuestos (D91): el verde de la marca, en el resto
/// de la app, no cambia.
///
/// Él dio los del modo claro; los del oscuro conservan los degradados, con
/// pasteles y rieles oscuros.
@immutable
final class ReportChartColors {
  const ReportChartColors({
    required this.income,
    required this.expense,
    required this.empty,
    required this.grid,
    required this.card,
    required this.cardShadow,
  });

  /// Ingresos, saldo y lo positivo.
  final ReportTone income;

  /// Gastos, deuda y lo negativo.
  final ReportTone expense;

  /// Meses sin datos y rieles.
  final Color empty;

  /// Líneas de guía y divisores.
  final Color grid;

  final Color card;
  final List<BoxShadow> cardShadow;

  static const light = ReportChartColors(
    income: ReportTone(
      start: Color(0xFF6CFF8E),
      end: Color(0xFF1CC33F),
      soft: Color(0xFFC8F0D2),
      text: Color(0xFF1DB53C),
      onSoft: Color(0xFF0B6B22),
    ),
    expense: ReportTone(
      start: Color(0xFFFF6B61),
      end: Color(0xFFE2342A),
      soft: Color(0xFFF6D0CE),
      text: Color(0xFFD42B21),
      onSoft: Color(0xFFA3201A),
    ),
    empty: Color(0xFFF2F2F2),
    grid: Color(0xFFEAEAEC),
    card: AppPalette.paper,
    cardShadow: [
      BoxShadow(color: Color(0x12000000), blurRadius: 24, offset: Offset(0, 6)),
      BoxShadow(color: Color(0x0A000000), blurRadius: 3),
    ],
  );

  static const dark = ReportChartColors(
    income: ReportTone(
      start: Color(0xFF6CFF8E),
      end: Color(0xFF1CC33F),
      soft: Color(0xFF17432A),
      text: Color(0xFF62EC82),
      onSoft: Color(0xFF8DF7A6),
    ),
    expense: ReportTone(
      start: Color(0xFFFF6B61),
      end: Color(0xFFE2342A),
      soft: Color(0xFF50221F),
      text: Color(0xFFFF8F87),
      onSoft: Color(0xFFFFB3AD),
    ),
    empty: Color(0xFF35342F),
    grid: Color(0xFF35342F),
    card: AppPalette.graphite,
    cardShadow: [],
  );

  static ReportChartColors of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? dark : light;
}

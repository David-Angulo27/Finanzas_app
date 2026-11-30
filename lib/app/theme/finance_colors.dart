import 'package:material_ui/material_ui.dart';

import 'palette.dart';

/// Colores con significado financiero. Los widgets piden "color de ingreso" o
/// "color de deuda", nunca un color concreto, para que el significado sea
/// coherente en toda la app y en ambos temas.
@immutable
final class FinanceColors extends ThemeExtension<FinanceColors> {
  const FinanceColors({
    required this.income,
    required this.expense,
    required this.available,
    required this.debt,
    required this.warning,
    required this.chartIncome,
    required this.chartExpense,
    required this.heroStart,
    required this.heroMid,
    required this.heroEnd,
    required this.onHero,
    required this.donut,
  });

  final Color income;
  final Color expense;
  final Color available;
  final Color debt;
  final Color warning;

  /// Series de gráficos: ingresos (y saldo) y gastos (y deuda).
  final Color chartIncome;
  final Color chartExpense;

  /// Degradado de la tarjeta del saldo (de abajo a la izquierda hacia arriba
  /// a la derecha) y el color del texto encima. El texto queda sobre el
  /// tramo [heroStart]–[heroMid] (blanco ≥ 5,3:1); el verde claro [heroEnd]
  /// solo llega a la esquina superior derecha, sin texto.
  final Color heroStart;
  final Color heroMid;
  final Color heroEnd;
  final Color onHero;

  /// Porciones de la dona de gastos, de la mayor a la menor.
  final List<Color> donut;

  static const light = FinanceColors(
    income: AppPalette.income,
    expense: AppPalette.errorLight,
    available: AppPalette.ink,
    debt: AppPalette.errorLight,
    warning: AppPalette.warningLight,
    chartIncome: AppPalette.chartIncomeLight,
    chartExpense: AppPalette.chartExpenseLight,
    heroStart: AppPalette.forest,
    heroMid: AppPalette.heroMidLight,
    heroEnd: AppPalette.lime,
    onHero: AppPalette.white,
    donut: AppPalette.donutLight,
  );

  static const dark = FinanceColors(
    income: AppPalette.neon,
    expense: AppPalette.errorDark,
    available: AppPalette.chalk,
    debt: AppPalette.errorDark,
    warning: AppPalette.warningDark,
    chartIncome: AppPalette.chartIncomeDark,
    chartExpense: AppPalette.chartExpenseDark,
    heroStart: AppPalette.deepPine,
    heroMid: AppPalette.heroMidDark,
    heroEnd: AppPalette.meadow,
    onHero: AppPalette.white,
    donut: AppPalette.donutDark,
  );

  static FinanceColors of(BuildContext context) =>
      Theme.of(context).extension<FinanceColors>()!;

  @override
  FinanceColors copyWith({
    Color? income,
    Color? expense,
    Color? available,
    Color? debt,
    Color? warning,
    Color? chartIncome,
    Color? chartExpense,
    Color? heroStart,
    Color? heroMid,
    Color? heroEnd,
    Color? onHero,
    List<Color>? donut,
  }) => FinanceColors(
    income: income ?? this.income,
    expense: expense ?? this.expense,
    available: available ?? this.available,
    debt: debt ?? this.debt,
    warning: warning ?? this.warning,
    chartIncome: chartIncome ?? this.chartIncome,
    chartExpense: chartExpense ?? this.chartExpense,
    heroStart: heroStart ?? this.heroStart,
    heroMid: heroMid ?? this.heroMid,
    heroEnd: heroEnd ?? this.heroEnd,
    onHero: onHero ?? this.onHero,
    donut: donut ?? this.donut,
  );

  @override
  FinanceColors lerp(FinanceColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return FinanceColors(
      income: mix(income, other.income),
      expense: mix(expense, other.expense),
      available: mix(available, other.available),
      debt: mix(debt, other.debt),
      warning: mix(warning, other.warning),
      chartIncome: mix(chartIncome, other.chartIncome),
      chartExpense: mix(chartExpense, other.chartExpense),
      heroStart: mix(heroStart, other.heroStart),
      heroMid: mix(heroMid, other.heroMid),
      heroEnd: mix(heroEnd, other.heroEnd),
      onHero: mix(onHero, other.onHero),
      donut: [
        for (var i = 0; i < donut.length; i++)
          mix(donut[i], other.donut[i % other.donut.length]),
      ],
    );
  }
}

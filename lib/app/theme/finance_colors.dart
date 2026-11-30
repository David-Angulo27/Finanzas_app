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
  });

  final Color income;
  final Color expense;
  final Color available;
  final Color debt;
  final Color warning;

  /// Series de gráficos: ingresos (y saldo) y gastos (y deuda).
  final Color chartIncome;
  final Color chartExpense;

  static const light = FinanceColors(
    income: AppPalette.forest,
    expense: AppPalette.errorLight,
    available: AppPalette.navy,
    debt: AppPalette.errorLight,
    warning: AppPalette.warningLight,
    chartIncome: AppPalette.chartIncomeLight,
    chartExpense: AppPalette.chartExpenseLight,
  );

  static const dark = FinanceColors(
    income: AppPalette.mintLight,
    expense: AppPalette.errorDark,
    available: AppPalette.mist,
    debt: AppPalette.errorDark,
    warning: AppPalette.warningDark,
    chartIncome: AppPalette.chartIncomeDark,
    chartExpense: AppPalette.chartExpenseDark,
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
  }) => FinanceColors(
    income: income ?? this.income,
    expense: expense ?? this.expense,
    available: available ?? this.available,
    debt: debt ?? this.debt,
    warning: warning ?? this.warning,
    chartIncome: chartIncome ?? this.chartIncome,
    chartExpense: chartExpense ?? this.chartExpense,
  );

  @override
  FinanceColors lerp(FinanceColors? other, double t) {
    if (other == null) return this;
    return FinanceColors(
      income: Color.lerp(income, other.income, t)!,
      expense: Color.lerp(expense, other.expense, t)!,
      available: Color.lerp(available, other.available, t)!,
      debt: Color.lerp(debt, other.debt, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      chartIncome: Color.lerp(chartIncome, other.chartIncome, t)!,
      chartExpense: Color.lerp(chartExpense, other.chartExpense, t)!,
    );
  }
}

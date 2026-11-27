import 'package:material_ui/material_ui.dart';

import '../../app/theme/finance_colors.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';

/// Cómo colorear un importe.
enum MoneyTone {
  /// Sin color especial (transferencias, saldos neutros).
  neutral,

  /// Positivo = ingreso (verde), negativo = gasto (rojo), con signo.
  signed,

  /// Siempre color de deuda.
  debt,
}

class MoneyText extends StatelessWidget {
  const MoneyText(
    this.money, {
    this.tone = MoneyTone.neutral,
    this.style,
    this.showPlus = false,
    super.key,
  });

  final Money money;
  final MoneyTone tone;
  final TextStyle? style;

  /// Muestra "+" en importes positivos (útil en listas de movimientos).
  final bool showPlus;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceColors.of(context);
    final color = switch (tone) {
      MoneyTone.neutral => null,
      MoneyTone.debt => colors.debt,
      MoneyTone.signed when money.isNegative => colors.expense,
      MoneyTone.signed when money.isPositive => colors.income,
      MoneyTone.signed => null,
    };
    final text = MoneyFormatter.format(money);
    return Text(
      showPlus && money.isPositive ? '+$text' : text,
      style: (style ?? DefaultTextStyle.of(context).style).copyWith(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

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

/// Importe que, al cambiar, pasa de la cifra anterior a la nueva en un
/// instante (solo visual: el valor final es siempre el exacto). Las cifras
/// intermedias se calculan con enteros. Sin animación si el sistema pide
/// reducir el movimiento; el lector de pantalla solo lee el valor final.
class AnimatedMoneyText extends StatelessWidget {
  const AnimatedMoneyText(
    this.money, {
    this.tone = MoneyTone.neutral,
    this.style,
    super.key,
  });

  final Money money;
  final MoneyTone tone;
  final TextStyle? style;

  static const _steps = 1000;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return Semantics(
      label: MoneyFormatter.format(money),
      excludeSemantics: true,
      child: TweenAnimationBuilder<int>(
        // La moneda en la clave: al cambiar de moneda no se mezclan cifras.
        key: ValueKey(money.currencyCode),
        tween: _MinorTween(end: money.minor),
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        builder: (context, minor, _) => MoneyText(
          Money(minor, money.currencyCode),
          tone: tone,
          style: style,
        ),
      ),
    );
  }
}

/// Interpola unidades mínimas con aritmética entera.
final class _MinorTween extends Tween<int> {
  _MinorTween({required int end}) : super(end: end);

  @override
  int lerp(double t) {
    final from = begin ?? end!;
    final progress = (t * AnimatedMoneyText._steps).round();
    return from + (end! - from) * progress ~/ AnimatedMoneyText._steps;
  }
}

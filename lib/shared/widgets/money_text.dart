import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_typography.dart';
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
    final base = style ?? DefaultTextStyle.of(context).style;
    final weight = base.fontWeight ?? FontWeight.w400;
    return Text(
      showPlus && money.isPositive ? '+$text' : text,
      style: base.copyWith(
        color: color,
        // Los importes van siempre en negrita, con números del mismo ancho.
        fontWeight: weight.value < 700 ? FontWeight.w700 : weight,
        fontFeatures: AppTypography.tabular,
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

/// Importe que sube de 0 a su valor según [progress] (0 → 1), en aritmética
/// entera. Al terminar muestra exactamente [money]. SOLO lo usa la tarjeta del
/// saldo de Inicio (D62); el lector de pantalla lee siempre el valor final.
class CountUpMoney extends StatelessWidget {
  const CountUpMoney(
    this.money, {
    required this.progress,
    this.style,
    this.builder,
    super.key,
  });

  final Money money;
  final Animation<double> progress;
  final TextStyle? style;

  /// Cómo mostrar el importe cuando ya terminó de contar.
  final Widget Function(Money money, TextStyle? style)? builder;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: progress,
    builder: (context, _) {
      if (progress.value >= 1) {
        return builder?.call(money, style) ?? MoneyText(money, style: style);
      }
      final step = (progress.value * AnimatedMoneyText._steps).round();
      return Semantics(
        label: MoneyFormatter.format(money),
        excludeSemantics: true,
        child: MoneyText(
          Money(
            money.minor * step ~/ AnimatedMoneyText._steps,
            money.currencyCode,
          ),
          style: style,
        ),
      );
    },
  );
}

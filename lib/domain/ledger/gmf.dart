import '../../core/money/currency.dart';
import '../../core/money/money.dart';

/// El cuatro por mil (GMF, D106): el impuesto que cobran los bancos en
/// Colombia al mover dinero. Lo registra la persona cuando quiere: la app
/// nunca decide si una operación está gravada o exenta.
///
/// Se guarda en el movimiento, aparte de su valor original, y se suma a lo
/// que descuenta la cuenta (o se resta de lo que recibe). No es otro
/// movimiento ni una categoría: así nunca se cuenta dos veces.
abstract final class Gmf {
  /// "4×1.000".
  static const label = '4×1.000';

  /// Solo en pesos colombianos, sin convertir monedas.
  static const currencyCode = 'COP';

  /// El 0,4 %: cuatro por cada mil.
  static const perThousand = 4;

  /// Se puede usar en un movimiento de [code].
  static bool appliesTo(String code) => code == currencyCode;

  /// El 0,4 % de [amount], redondeado al peso (los bancos no cobran
  /// centavos): $100.000 → $400. Cero si el importe es muy pequeño.
  static Money suggest(Money amount) {
    final factor = Currencies.byCode(amount.currencyCode).minorFactor;
    final unit = 1000 * factor;
    final pesos = (amount.minor.abs() * perThousand + unit ~/ 2) ~/ unit;
    return Money(pesos * factor, amount.currencyCode);
  }

  /// Al cambiar el importe de [before] a [after]: si el impuesto era el
  /// calculado, se calcula de nuevo; si la persona escribió otro (lo que
  /// cobró su banco), se respeta.
  static Money? rescale(Money? gmf, Money before, Money after) {
    if (gmf == null || before == after) return gmf;
    return gmf == suggest(before) ? suggest(after) : gmf;
  }
}

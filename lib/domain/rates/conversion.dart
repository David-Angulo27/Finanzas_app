import '../../core/money/currency.dart';
import '../../core/money/exchange_rate.dart';
import '../../core/money/money.dart';
import '../errors.dart';
import '../ledger/transaction.dart';

/// Un importe que se escribe en una moneda y mueve una o dos cuentas que
/// pueden estar en otra.
final class Conversion {
  /// [main] es la moneda de la cuenta principal; [other], la de la segunda
  /// (destino, tarjeta o deuda), si la hay. [chosen] es la que eligió el
  /// usuario para escribir el importe (por defecto, la de la cuenta).
  Conversion({required this.main, String? other, String? chosen})
    : other = other ?? main,
      currency = _valid(main, other ?? main, chosen);

  final String main;
  final String other;

  /// Moneda en la que se escribe el importe.
  final String currency;

  static String _valid(String main, String other, String? chosen) {
    if (chosen == null) return main;
    // Entre dos cuentas de monedas distintas solo sirven las suyas.
    return main == other || chosen == main || chosen == other ? chosen : main;
  }

  /// Monedas entre las que se puede elegir.
  List<String> get options =>
      main == other ? [for (final c in Currencies.all) c.code] : [main, other];

  /// Moneda a la que hay que convertir; `null` si no hace falta.
  String? get counter => currency != main
      ? main
      : other == main
      ? null
      : other;

  bool get isNeeded => counter != null;

  /// Lo que se guarda: el importe en la moneda de la cuenta principal y, si
  /// interviene otra, la conversión.
  ///
  /// Si el usuario corrigió el total ([total], en la moneda [counter]), la
  /// tasa sale de los dos importes; si no, se usa [rate].
  ({Money amount, CurrencyExchange? exchange}) resolve(
    Money typed, {
    ExchangeRate? rate,
    Money? total,
  }) {
    final to = counter;
    if (to == null) return (amount: typed, exchange: null);
    if (typed.currencyCode != currency) {
      throw CurrencyMismatchException(typed.currencyCode, currency);
    }
    final Money converted;
    final ExchangeRate? used;
    if (total != null) {
      converted = total;
      used = ExchangeRate.between(typed, total);
    } else {
      used = rate;
      if (rate != null && !rate.isFor(currency, to)) {
        throw const DomainException('La tasa es de otras monedas.');
      }
      converted = rate?.convert(typed) ?? Money.zero(to);
    }
    if (used == null) {
      throw const DomainException('Escribe la tasa de cambio.');
    }
    if (!converted.isPositive) {
      throw const DomainException('Con esa tasa el importe da cero. Revísala.');
    }
    return currency == main
        ? (
            amount: typed,
            exchange: CurrencyExchange(original: converted, rate: used),
          )
        : (
            amount: converted,
            exchange: CurrencyExchange(original: typed, rate: used),
          );
  }
}

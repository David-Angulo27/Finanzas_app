import 'currency.dart';

/// Se lanza al intentar operar importes de monedas distintas.
///
/// La aplicación nunca convierte monedas en silencio: una conversión debe ser
/// una operación explícita que guarde importe original, moneda y tasa.
final class CurrencyMismatchException implements Exception {
  const CurrencyMismatchException(this.left, this.right);

  final String left;
  final String right;

  @override
  String toString() =>
      'CurrencyMismatchException: no se pueden combinar $left y $right '
      'sin una conversión explícita';
}

/// Importe de dinero inmutable.
///
/// [minor] está en la unidad mínima de la moneda (centavos para COP/USD/EUR):
/// `Money(2500000, 'COP')` = $25.000. Nunca se usa `double` para dinero.
final class Money implements Comparable<Money> {
  const Money(this.minor, this.currencyCode);

  const Money.zero(this.currencyCode) : minor = 0;

  /// Crea un importe a partir de unidades mayores enteras: `Money.major(25000, 'COP')`.
  factory Money.major(int major, String currencyCode) =>
      Money(major * Currencies.byCode(currencyCode).minorFactor, currencyCode);

  final int minor;
  final String currencyCode;

  Currency get currency => Currencies.byCode(currencyCode);

  bool get isZero => minor == 0;
  bool get isNegative => minor < 0;
  bool get isPositive => minor > 0;

  Money operator +(Money other) {
    _checkSameCurrency(other);
    return Money(minor + other.minor, currencyCode);
  }

  Money operator -(Money other) {
    _checkSameCurrency(other);
    return Money(minor - other.minor, currencyCode);
  }

  Money operator -() => Money(-minor, currencyCode);

  Money abs() => minor < 0 ? -this : this;

  bool operator <(Money other) => compareTo(other) < 0;
  bool operator >(Money other) => compareTo(other) > 0;
  bool operator <=(Money other) => compareTo(other) <= 0;
  bool operator >=(Money other) => compareTo(other) >= 0;

  @override
  int compareTo(Money other) {
    _checkSameCurrency(other);
    return minor.compareTo(other.minor);
  }

  void _checkSameCurrency(Money other) {
    if (other.currencyCode != currencyCode) {
      throw CurrencyMismatchException(currencyCode, other.currencyCode);
    }
  }

  @override
  bool operator ==(Object other) =>
      other is Money &&
      other.minor == minor &&
      other.currencyCode == currencyCode;

  @override
  int get hashCode => Object.hash(minor, currencyCode);

  @override
  String toString() => 'Money($minor $currencyCode)';
}

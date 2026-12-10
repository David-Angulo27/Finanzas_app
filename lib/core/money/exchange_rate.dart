import 'currency.dart';
import 'money.dart';

/// Tasa de cambio entre dos monedas: "1 [base] = X [quote]".
///
/// Siempre se expresa como se dice en Colombia (1 dólar = tantos pesos, 1
/// euro = tantos pesos, 1 euro = tantos dólares), sin importar hacia dónde se
/// convierta. El valor es un entero en millonésimas ([micros]): 4.100,25 se
/// guarda como 4100250000. Nunca se usa `double`.
final class ExchangeRate {
  /// [micros] millonésimas de [quote] por cada [base]. El par debe venir ya
  /// en su orden (ver [pairOf]); para dos monedas cualesquiera usar [of].
  ExchangeRate._(this.base, this.quote, this.micros);

  /// Tasa entre [a] y [b], en cualquier orden.
  factory ExchangeRate.of(String a, String b, int micros) {
    if (micros <= 0 || micros > maxMicros) {
      throw ArgumentError.value(micros, 'micros', 'Tasa fuera de rango');
    }
    final (:base, :quote) = pairOf(a, b);
    return ExchangeRate._(base, quote, micros);
  }

  static const _scale = 1000000;

  /// Mil millones por unidad: más que suficiente, y protege de un error de
  /// tecleo.
  static const maxMicros = 1000000000 * _scale;

  /// Decimales que admite una tasa.
  static const maxDecimals = 6;

  final String base;
  final String quote;
  final int micros;

  /// El par en su orden habitual: la moneda que vale más va primero.
  static ({String base, String quote}) pairOf(String a, String b) {
    // El catálogo va de la que menos vale (COP) a la que más (EUR).
    int rank(String code) => Currencies.all.indexOf(Currencies.byCode(code));
    if (a == b) {
      throw ArgumentError.value(b, 'b', 'Las monedas deben ser distintas');
    }
    return rank(a) > rank(b) ? (base: a, quote: b) : (base: b, quote: a);
  }

  bool isFor(String a, String b) =>
      (a == base && b == quote) || (a == quote && b == base);

  /// Convierte [money] a la otra moneda del par, redondeando a la unidad que
  /// se muestra (pesos enteros, centavos de dólar).
  Money convert(Money money) {
    if (money.currencyCode != base && money.currencyCode != quote) {
      throw CurrencyMismatchException(money.currencyCode, '$base/$quote');
    }
    final toQuote = money.currencyCode == base;
    final target = Currencies.byCode(toQuote ? quote : base);
    final rate = BigInt.from(micros);
    final scale = BigInt.from(_scale);
    final from = BigInt.from(money.currency.minorFactor);
    final to = BigInt.from(target.minorFactor);
    final minor = BigInt.from(money.minor.abs());
    final unit = BigInt.from(target.visibleUnit);
    final units = toQuote
        ? _divide(minor * rate * to, scale * from * unit)
        : _divide(minor * scale * to, rate * from * unit);
    final result = (units * unit).toInt();
    return Money(money.isNegative ? -result : result, target.code);
  }

  /// La tasa que resulta de dos importes ("pagué 20 dólares y me cobraron
  /// 82.347 pesos"). `null` si alguno no es positivo, si son de la misma
  /// moneda o si la tasa no tiene sentido.
  static ExchangeRate? between(Money a, Money b) {
    if (!a.isPositive || !b.isPositive || a.currencyCode == b.currencyCode) {
      return null;
    }
    final (:base, quote: _) = pairOf(a.currencyCode, b.currencyCode);
    final (strong, weak) = a.currencyCode == base ? (a, b) : (b, a);
    final micros = _divide(
      BigInt.from(weak.minor) *
          BigInt.from(_scale) *
          BigInt.from(strong.currency.minorFactor),
      BigInt.from(strong.minor) * BigInt.from(weak.currency.minorFactor),
    );
    if (micros <= BigInt.zero || micros > BigInt.from(maxMicros)) return null;
    return ExchangeRate.of(a.currencyCode, b.currencyCode, micros.toInt());
  }

  /// ¿[a] y [b] son el mismo dinero con esta tasa? Admite la diferencia del
  /// redondeo (una unidad visible, o una millonésima del importe).
  bool matches(Money a, Money b) {
    if (!isFor(a.currencyCode, b.currencyCode)) return false;
    bool close(Money real, Money expected) {
      final unit = real.currency.visibleUnit;
      final relative = real.minor.abs() ~/ _scale;
      return (real.minor - expected.minor).abs() <=
          (unit > relative ? unit : relative);
    }

    return close(a, convert(b)) || close(b, convert(a));
  }

  static BigInt _divide(BigInt a, BigInt b) => (a + b ~/ BigInt.two) ~/ b;

  /// Solo el número, como se escribe en Colombia: "4.100,25".
  String get valueText => formatDecimal(micros, maxDecimals);

  /// "1 USD = $4.100,25".
  String get label => '1 $base = ${Currencies.byCode(quote).symbol}$valueText';

  /// Lee "4.100,25" como la tasa entre [a] y [b]; `null` si no es válida.
  static ExchangeRate? tryParse(String text, String a, String b) {
    final micros = parseDecimal(text, maxDecimals);
    if (micros == null || micros <= 0 || micros > maxMicros) return null;
    return ExchangeRate.of(a, b, micros);
  }

  @override
  bool operator ==(Object other) =>
      other is ExchangeRate &&
      other.base == base &&
      other.quote == quote &&
      other.micros == micros;

  @override
  int get hashCode => Object.hash(base, quote, micros);

  @override
  String toString() => label;
}

/// Número decimal guardado como entero: 41002500 con 4 decimales →
/// "4.100,25". Sin ceros de sobra.
String formatDecimal(int value, int decimals) {
  final digits = value.abs().toString().padLeft(decimals + 1, '0');
  final whole = digits.substring(0, digits.length - decimals);
  final fraction = digits
      .substring(digits.length - decimals)
      .replaceAll(RegExp(r'0+$'), '');
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+$)'),
    (_) => '.',
  );
  return '${value < 0 ? '-' : ''}$grouped'
      '${fraction.isEmpty ? '' : ',$fraction'}';
}

/// Lee "4.100,25" o "4100,25" como entero con [decimals] decimales. Como en
/// los importes, el punto solo separa miles. `null` si no es válido.
int? parseDecimal(String text, int decimals) {
  final match = RegExp(r'^(\d{1,3}(?:\.\d{3})+|\d{1,12})(?:,(\d*))?$')
      .firstMatch(text.trim().replaceAll(' ', ''));
  if (match == null) return null;
  final fraction = match.group(2) ?? '';
  if (fraction.length > decimals) return null;
  final whole = match.group(1)!.replaceAll('.', '');
  return int.tryParse('$whole${fraction.padRight(decimals, '0')}');
}

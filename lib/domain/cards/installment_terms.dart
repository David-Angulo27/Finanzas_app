import 'dart:math' as math;

import '../../core/money/exchange_rate.dart';
import '../../core/money/money.dart';
import '../errors.dart';

/// Cómo expresa la tasa el banco.
enum InterestBasis {
  monthly('mensual', 'Mensual'),
  annual('E.A.', 'Efectiva anual (E.A.)');

  const InterestBasis(this.short, this.label);

  final String short;
  final String label;
}

/// Tasa de interés. [ppm] son partes por millón: 1,85 % = 18500 (hasta 4
/// decimales de porcentaje). Entero, como el dinero.
final class InterestRate {
  const InterestRate(this.ppm, this.basis);

  final int ppm;
  final InterestBasis basis;

  /// 100 %.
  static const maxPpm = 1000000;
  static const maxDecimals = 4;

  bool get isValid => ppm > 0 && ppm <= maxPpm;

  /// La misma tasa por mes. Una efectiva anual no se divide entre 12: se
  /// convierte con (1 + EA)^(1/12) − 1.
  int get monthlyPpm => switch (basis) {
    InterestBasis.monthly => ppm,
    InterestBasis.annual =>
      ((math.pow(1 + ppm / 1000000, 1 / 12) - 1) * 1000000).round(),
  };

  /// Interés de un mes sobre [balance], en la unidad visible de la moneda
  /// (pesos enteros, centavos de dólar).
  Money monthlyInterest(Money balance) {
    final unit = balance.currency.visibleUnit;
    final divisor = BigInt.from(1000000) * BigInt.from(unit);
    final units =
        (BigInt.from(balance.minor) * BigInt.from(monthlyPpm) +
            divisor ~/ BigInt.two) ~/
        divisor;
    return Money(units.toInt() * unit, balance.currencyCode);
  }

  /// Solo el número: "1,85".
  String get valueText => formatDecimal(ppm, maxDecimals);

  /// "1,85 % mensual".
  String get label => '$valueText % ${basis.short}';

  static InterestRate? tryParse(String text, InterestBasis basis) {
    final ppm = parseDecimal(text, maxDecimals);
    if (ppm == null) return null;
    final rate = InterestRate(ppm, basis);
    return rate.isValid ? rate : null;
  }

  @override
  bool operator ==(Object other) =>
      other is InterestRate && other.ppm == ppm && other.basis == basis;

  @override
  int get hashCode => Object.hash(ppm, basis);

  @override
  String toString() => label;
}

/// Condiciones de una compra a cuotas: tasa cero, o una tasa desde cierta
/// cuota (las anteriores no pagan intereses), con una nota que la explica.
final class InstallmentTerms {
  const InstallmentTerms({this.rate, this.fromNumber = 1, this.note});

  static const zero = InstallmentTerms();
  static const maxNote = 200;

  /// `null` = tasa cero.
  final InterestRate? rate;

  /// Primera cuota que paga intereses. Con tasa cero no se usa.
  final int fromNumber;

  /// Nota del usuario sobre cómo funciona ("0 % los 3 primeros meses por
  /// aniversario del almacén").
  final String? note;

  bool get isZero => rate == null;

  /// Interés estimado de la cuota [number]: un mes sobre el capital que
  /// falta por pagar al llegar a ella ([balance], que la incluye).
  Money interestFor(int number, Money balance) {
    final r = rate;
    return r == null || number < fromNumber
        ? Money.zero(balance.currencyCode)
        : r.monthlyInterest(balance);
  }

  /// Interés estimado de cada cuota del calendario, en orden. [firstNumber]
  /// es el número de la primera (un plan anterior a la app no empieza en 1).
  List<Money> interests(List<Money> principals, {int firstNumber = 1}) {
    final result = <Money>[];
    for (var i = 0; i < principals.length; i++) {
      final balance = principals
          .skip(i)
          .fold(Money.zero(principals.first.currencyCode), (s, p) => s + p);
      result.add(interestFor(firstNumber + i, balance));
    }
    return result;
  }

  /// Comprueba las condiciones de un plan de [count] cuotas.
  void validate(int count) {
    if (rate case final r? when !r.isValid) {
      throw const DomainException(
        'La tasa de interés debe ser mayor que 0 % y hasta 100 %. Si no '
        'tiene intereses, elige tasa cero.',
      );
    }
    if (rate != null && (fromNumber < 1 || fromNumber > count)) {
      throw DomainException(
        'Los intereses deben empezar entre la cuota 1 y la $count.',
      );
    }
    if ((note ?? '').trim().length > maxNote) {
      throw const DomainException('La nota admite máximo $maxNote caracteres.');
    }
  }

  @override
  bool operator ==(Object other) =>
      other is InstallmentTerms &&
      other.rate == rate &&
      (rate == null || other.fromNumber == fromNumber) &&
      _clean(other.note) == _clean(note);

  @override
  int get hashCode =>
      Object.hash(rate, rate == null ? null : fromNumber, _clean(note));

  static String _clean(String? text) => (text ?? '').trim();
}

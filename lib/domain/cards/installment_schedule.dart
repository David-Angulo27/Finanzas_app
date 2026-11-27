import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../errors.dart';
import 'card_cycle.dart';

/// Una cuota del calendario de pagos de una compra.
final class ScheduledInstallment {
  const ScheduledInstallment({
    required this.number,
    required this.dueDate,
    required this.principal,
  });

  final int number;
  final LocalDate dueDate;
  final Money principal;
}

/// Reparte el capital de una compra en cuotas mensuales.
abstract final class InstallmentSchedule {
  static const maxInstallments = 72;

  /// Divide [total] en [count] cuotas que vencen cada mes desde [firstDue].
  ///
  /// El reparto se hace en unidades visibles de la moneda (pesos enteros en
  /// COP): `$1.000.000 / 3` → `333.333 + 333.333 + 333.334`. El residuo va a
  /// la última cuota y la suma siempre es exactamente el total.
  static List<ScheduledInstallment> build({
    required Money total,
    required int count,
    required LocalDate firstDue,
    required CardCycle cycle,
    int firstNumber = 1,
  }) {
    if (count < 1 || count > maxInstallments) {
      throw const DomainException(
        'El número de cuotas debe estar entre 1 y $maxInstallments.',
      );
    }
    if (!total.isPositive) {
      throw const DomainException(
        'El valor a diferir debe ser mayor que cero.',
      );
    }

    final currency = total.currency;
    var unit = 1;
    for (var i = 0; i < currency.minorUnits - currency.displayDecimals; i++) {
      unit *= 10;
    }
    // Si el total no es múltiplo de la unidad visible, se reparte al centavo.
    if (total.minor % unit != 0) unit = 1;

    final units = total.minor ~/ unit;
    if (units < count) {
      throw const DomainException(
        'El valor es demasiado pequeño para ese número de cuotas.',
      );
    }
    final base = units ~/ count;
    final remainder = units - base * count;

    return [
      for (var i = 0; i < count; i++)
        ScheduledInstallment(
          number: firstNumber + i,
          dueDate: cycle.addMonths(firstDue, i),
          principal: Money(
            (base + (i == count - 1 ? remainder : 0)) * unit,
            total.currencyCode,
          ),
        ),
    ];
  }
}

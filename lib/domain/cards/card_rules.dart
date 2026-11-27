import '../../core/local_date.dart';
import '../errors.dart';
import 'card.dart';
import 'card_cycle.dart';

/// Reglas de tarjetas que no dependen de la base de datos.
abstract final class CardRules {
  /// Valida los datos de una tarjeta antes de guardarla.
  static void validate(CardInput input) {
    if (input.statementDay < 1 || input.statementDay > 31) {
      throw const DomainException('El día de corte debe estar entre 1 y 31.');
    }
    if (input.dueDay < 1 || input.dueDay > 31) {
      throw const DomainException(
        'El día límite de pago debe estar entre 1 y 31.',
      );
    }
    if (input.statementDay == input.dueDay) {
      throw const DomainException(
        'El día de corte y el día de pago no pueden ser el mismo.',
      );
    }
    if (input.creditLimit.currencyCode != input.currencyCode ||
        input.currentDebt.currencyCode != input.currencyCode) {
      throw const DomainException(
        'El cupo y la deuda deben estar en la moneda de la tarjeta.',
      );
    }
    if (input.creditLimit.isNegative) {
      throw const DomainException('El cupo no puede ser negativo.');
    }
    if (input.currentDebt.isNegative) {
      throw const DomainException(
        'La deuda actual no puede ser negativa. Si tienes saldo a favor, '
        'regístralo como un pago.',
      );
    }
    final fee = input.fee;
    if (fee != null) {
      if (fee.amount.currencyCode != input.currencyCode) {
        throw const DomainException(
          'La cuota de manejo debe estar en la moneda de la tarjeta.',
        );
      }
      if (!fee.amount.isPositive) {
        throw const DomainException(
          'La cuota de manejo debe ser mayor que cero (o desactívala).',
        );
      }
      if (fee.nextChargeDate.isBefore(input.openingDate)) {
        throw const DomainException(
          'El próximo cobro de la cuota de manejo no puede ser anterior a la '
          'fecha desde la que registras la tarjeta.',
        );
      }
    }
  }

  /// Fecha del cobro siguiente a [charge]: misma fecha de corte, tantos meses
  /// después como indique la frecuencia.
  static LocalDate nextFeeDate(
    LocalDate charge,
    FeeFrequency frequency,
    int statementDay,
  ) => CardCycle.clampDay(
    charge.year,
    charge.month + frequency.months,
    statementDay,
  );

  /// Cobros de cuota de manejo pendientes hasta [today] (incluido) y la
  /// siguiente fecha de cobro después de ellos.
  static ({List<LocalDate> due, LocalDate next}) dueFees(
    HandlingFee fee,
    int statementDay,
    LocalDate today,
  ) {
    const maxCatchUp = 120;
    final due = <LocalDate>[];
    var next = fee.nextChargeDate;
    while (!next.isAfter(today)) {
      if (due.length >= maxCatchUp) {
        throw const DomainException(
          'Hay demasiadas cuotas de manejo pendientes. Revisa la fecha del '
          'próximo cobro de la tarjeta.',
        );
      }
      due.add(next);
      next = nextFeeDate(next, fee.frequency, statementDay);
    }
    return (due: due, next: next);
  }
}

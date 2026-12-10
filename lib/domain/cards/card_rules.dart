import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import '../errors.dart';
import 'card.dart';
import 'card_cycle.dart';
import 'installment_schedule.dart';

/// Reglas de tarjetas que no dependen de la base de datos.
abstract final class CardRules {
  /// Valida un plan anterior a la app y arma sus cuotas pendientes.
  ///
  /// [openingDebt] es la deuda inicial de la tarjeta y [otherLegacyPending]
  /// lo que suman los demás planes anteriores: todos juntos no pueden
  /// superarla, porque esas cuotas son parte de esa deuda (no deuda nueva).
  static List<ScheduledInstallment> legacySchedule(
    LegacyPlanInput input, {
    required Money openingDebt,
    required Money otherLegacyPending,
    required CardCycle cycle,
  }) {
    final description = input.description.trim();
    if (description.isEmpty || description.length > 60) {
      throw const DomainException(
        'Escribe qué compraste (máximo 60 caracteres).',
      );
    }
    if (input.totalCount < 2 ||
        input.totalCount > InstallmentSchedule.maxInstallments) {
      throw const DomainException(
        'Una compra a cuotas tiene entre 2 y '
        '${InstallmentSchedule.maxInstallments} cuotas.',
      );
    }
    if (input.paidCount < 0 || input.paidCount >= input.totalCount) {
      throw const DomainException(
        'Las cuotas pagadas deben ser menos que el total de cuotas.',
      );
    }
    if (input.pending.currencyCode != openingDebt.currencyCode) {
      throw const DomainException(
        'El valor pendiente debe estar en la moneda de la tarjeta.',
      );
    }
    if (input.purchaseDate case final d? when d.isAfter(input.nextDue)) {
      throw const DomainException(
        'La próxima cuota no puede vencer antes de la compra.',
      );
    }
    input.terms.validate(input.totalCount);
    final available = openingDebt - otherLegacyPending;
    if (input.pending > available) {
      throw DomainException(
        available.isPositive
            ? 'Las cuotas pendientes superan la deuda con la que empezó la '
                  'tarjeta: como máximo ${MoneyFormatter.format(available)}. '
                  'Si la compra es posterior, regístrala como compra a cuotas.'
            : 'La tarjeta empezó sin deuda (o ya está repartida en otros '
                  'planes): las compras a cuotas posteriores se registran '
                  'como compra.',
      );
    }
    return InstallmentSchedule.build(
      total: input.pending,
      count: input.totalCount - input.paidCount,
      firstDue: input.nextDue,
      cycle: cycle,
      firstNumber: input.paidCount + 1,
    );
  }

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

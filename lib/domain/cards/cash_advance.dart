import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../errors.dart';
import '../ledger/transaction.dart';
import 'card_cycle.dart';
import 'installment_schedule.dart';
import 'installment_terms.dart';

/// Cómo cobra el banco la comisión de un avance (D100). Las dos son un
/// gasto ("Intereses y comisiones"); cambia de dónde sale, para no contarla
/// dos veces.
enum AdvanceFeeMode {
  /// Se suma a la deuda de la tarjeta: la cuenta recibe todo el avance.
  financed('La cobra la tarjeta'),

  /// Sale del dinero del avance: la cuenta recibe el avance menos ella.
  deducted('La descuentan del dinero');

  const AdvanceFeeMode(this.label);

  final String label;
}

/// Un avance con su comisión, listo para registrarse.
final class CashAdvanceInput {
  const CashAdvanceInput({
    required this.advance,
    this.fee,
    this.feeMode = AdvanceFeeMode.financed,
  });

  final CashAdvanceDraft advance;

  /// En la moneda de la tarjeta; `null` = sin comisión.
  final Money? fee;
  final AdvanceFeeMode feeMode;

  /// Lo que no depende de la base de datos. Las cuentas, la tasa de cambio
  /// y las cuotas las valida `LedgerRules` con el borrador.
  void validate() {
    final f = fee;
    if (f == null) return;
    if (!f.isPositive) {
      throw const DomainException('La comisión debe ser mayor que cero.');
    }
    if (f.currencyCode != advance.amount.currencyCode) {
      throw const DomainException('La comisión va en la moneda de la tarjeta.');
    }
    if (feeMode == AdvanceFeeMode.deducted) {
      if (advance.exchange != null) {
        throw const DomainException(
          'Si el dinero llega en otra moneda, registra la comisión como '
          'cobrada por la tarjeta.',
        );
      }
      if (f.minor >= advance.amount.minor) {
        throw const DomainException(
          'La comisión descontada debe ser menor que el avance.',
        );
      }
    }
  }

  /// Lo que llega a la cuenta, en la moneda de la tarjeta (sin otra moneda).
  Money get received => fee != null && feeMode == AdvanceFeeMode.deducted
      ? advance.amount - fee!
      : advance.amount;
}

/// Una cuota de la simulación.
final class AdvanceInstallmentRow {
  const AdvanceInstallmentRow({
    required this.number,
    required this.dueDate,
    required this.principal,
    required this.interest,
  });

  final int number;
  final LocalDate dueDate;
  final Money principal;
  final Money interest;

  Money get total => principal + interest;
}

/// Simulación de un avance antes de guardarlo (D100): el calendario de
/// cuotas, los intereses estimados y lo que se termina pagando. Usa el
/// mismo reparto e interés de las compras a cuotas, así que coincide con
/// lo que la app registrará.
final class CashAdvanceSimulation {
  const CashAdvanceSimulation({required this.rows, required this.fee});

  /// [amount] es el capital del avance; las cuotas vencen desde la primera
  /// fecha de pago después de [date], con el ciclo de la tarjeta.
  factory CashAdvanceSimulation.of({
    required Money amount,
    required LocalDate date,
    required int installments,
    required CardCycle cycle,
    InstallmentTerms? terms,
    Money? fee,
  }) {
    final schedule = InstallmentSchedule.build(
      total: amount,
      count: installments,
      firstDue: cycle.firstDueFor(date),
      cycle: cycle,
    );
    final interests = (terms ?? InstallmentTerms.zero).interests([
      for (final i in schedule) i.principal,
    ]);
    return CashAdvanceSimulation(
      rows: [
        for (var k = 0; k < schedule.length; k++)
          AdvanceInstallmentRow(
            number: schedule[k].number,
            dueDate: schedule[k].dueDate,
            principal: schedule[k].principal,
            interest: interests[k],
          ),
      ],
      fee: fee,
    );
  }

  final List<AdvanceInstallmentRow> rows;
  final Money? fee;

  String get _code => rows.first.principal.currencyCode;

  Money get principal =>
      rows.fold(Money.zero(_code), (s, r) => s + r.principal);
  Money get interest => rows.fold(Money.zero(_code), (s, r) => s + r.interest);

  /// Capital, intereses estimados y comisión.
  Money get totalPaid => principal + interest + (fee ?? Money.zero(_code));

  /// Lo que cuesta el avance: intereses y comisión.
  Money get cost => totalPaid - principal;
}

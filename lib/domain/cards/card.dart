import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../accounts/account.dart';
import '../institutions/account_look.dart';
import '../ledger/transaction.dart';
import '../recurring/recurring.dart';
import 'card_cycle.dart';
import 'cash_advance.dart';
import 'installment_terms.dart';

enum FeeFrequency {
  monthly(1, 'Mensual'),
  quarterly(3, 'Trimestral'),
  semiannual(6, 'Semestral'),
  annual(12, 'Anual');

  const FeeFrequency(this.months, this.label);

  final int months;
  final String label;
}

/// Cuota de manejo configurada en una tarjeta.
final class HandlingFee {
  const HandlingFee({
    required this.amount,
    required this.frequency,
    required this.nextChargeDate,
  });

  final Money amount;
  final FeeFrequency frequency;

  /// Próxima fecha en que se cargará. Al generar el cargo avanza según la
  /// frecuencia, en la misma transacción de base de datos (sin duplicados).
  final LocalDate nextChargeDate;
}

/// Datos propios de una tarjeta (además de los de su cuenta).
/// Nunca se guarda el número de la tarjeta.
final class CardDetails {
  const CardDetails({
    required this.creditLimit,
    required this.statementDay,
    required this.dueDay,
    this.fee,
  });

  final Money creditLimit;
  final int statementDay;
  final int dueDay;
  final HandlingFee? fee;

  CardCycle get cycle => CardCycle(statementDay: statementDay, dueDay: dueDay);
}

/// Cuota pendiente (para calcular lo que vence en el próximo pago).
final class PendingInstallment {
  const PendingInstallment({
    required this.dueDate,
    required this.principal,
    this.interest,
  });

  final LocalDate dueDate;
  final Money principal;

  /// Interés estimado que todavía no se ha registrado como cargo.
  final Money? interest;
}

/// Tarjeta con su deuda y cupo calculados.
final class CardSummary {
  const CardSummary({
    required this.account,
    required this.details,
    required this.balance,
    required this.pendingInstallments,
  });

  final Account account;
  final CardDetails details;

  /// Saldo de la cuenta de la tarjeta: negativo = deuda.
  final Money balance;
  final List<PendingInstallment> pendingInstallments;

  /// Deuda actual (positiva). Cero si la tarjeta tiene saldo a favor.
  Money get debt =>
      balance.isNegative ? -balance : Money.zero(balance.currencyCode);

  /// Saldo a favor (si se pagó de más).
  Money get creditBalance =>
      balance.isPositive ? balance : Money.zero(balance.currencyCode);

  /// Cupo disponible = cupo − deuda (negativo si se superó el cupo).
  Money get availableCredit => details.creditLimit - debt;

  LocalDate nextDue(LocalDate today) => details.cycle.nextDueFrom(today);

  /// Capital de cuotas pendientes que vencen hasta el próximo pago.
  Money installmentsDueBy(LocalDate date) => pendingInstallments
      .where((i) => !i.dueDate.isAfter(date))
      .fold(Money.zero(balance.currencyCode), (s, i) => s + i.principal);

  /// Capital pendiente de todas las compras a cuotas.
  Money get pendingPrincipal => pendingInstallments.fold(
    Money.zero(balance.currencyCode),
    (s, i) => s + i.principal,
  );

  /// Pago sugerido para la próxima fecha límite: toda la deuda MENOS las
  /// cuotas que vencen después. Incluye compras a 1 cuota, cargos y cuotas
  /// que ya vencieron. Es una estimación prudente (puede incluir compras
  /// posteriores al corte); el valor exacto lo da el extracto del banco.
  Money suggestedPayment(LocalDate today) {
    final due = nextDue(today);
    final later = pendingInstallments
        .where((i) => i.dueDate.isAfter(due))
        .fold(Money.zero(balance.currencyCode), (s, i) => s + i.principal);
    final suggested = debt - later;
    return suggested.isNegative ? Money.zero(balance.currencyCode) : suggested;
  }

  /// Intereses estimados de las cuotas que vencen hasta el próximo pago. No
  /// son parte de la deuda: se suman al registrarlos como cargo.
  Money interestDue(LocalDate today) {
    final due = nextDue(today);
    return pendingInstallments
        .where((i) => !i.dueDate.isAfter(due))
        .fold(
          Money.zero(balance.currencyCode),
          (s, i) => i.interest == null ? s : s + i.interest!,
        );
  }

  bool get isOverLimit => availableCredit.isNegative;
}

/// Datos para crear o editar una tarjeta.
final class CardInput {
  const CardInput({
    required this.name,
    required this.currencyCode,
    required this.creditLimit,
    required this.currentDebt,
    required this.openingDate,
    required this.statementDay,
    required this.dueDay,
    this.institution,
    this.lastDigits,
    this.look,
    this.fee,
  });

  final String name;
  final String? institution;
  final String? lastDigits;

  /// Igual que `AccountInput.look`.
  final AccountLook? look;
  final String currencyCode;
  final Money creditLimit;

  /// Deuda al empezar a usar la app (positiva). Se guarda como saldo inicial
  /// negativo de la cuenta de la tarjeta.
  final Money currentDebt;
  final LocalDate openingDate;
  final int statementDay;
  final int dueDay;
  final HandlingFee? fee;
}

final class InstallmentView {
  const InstallmentView({
    required this.id,
    required this.number,
    required this.dueDate,
    required this.principal,
    required this.isPaid,
    this.interest,
    this.isInterestRecorded = false,
    this.paidByTransactionId,
    this.paidManuallyOn,
  });

  final String id;
  final int number;
  final LocalDate dueDate;
  final Money principal;

  /// Interés estimado según la tasa de la compra; `null` si no tiene.
  final Money? interest;

  /// Sus intereses ya se registraron como cargo de la tarjeta.
  final bool isInterestRecorded;

  /// Interés que falta por registrar.
  Money? get pendingInterest => isInterestRecorded ? null : interest;

  /// Derivado: pagada a mano, o cubierta por un pago que no fue eliminado.
  final bool isPaid;
  final String? paidByTransactionId;
  final LocalDate? paidManuallyOn;
}

/// Compra a cuotas con su calendario.
final class InstallmentPlanView {
  const InstallmentPlanView({
    required this.id,
    required this.cardId,
    required this.cardName,
    required this.purchaseDate,
    required this.total,
    required this.installments,
    this.transactionId,
    this.priorPaidCount = 0,
    this.terms = InstallmentTerms.zero,
    this.priority = RecurringPriority.essential,
    this.description,
    this.categoryName,
    this.categoryEmoji,
    this.isAdvance = false,
    this.advanceFee,
    this.toAccountName,
  });

  final String id;

  /// Plan de un avance (D100), no de una compra.
  final bool isAdvance;

  /// Comisión del avance, si la hubo (vigente).
  final Money? advanceFee;

  /// Cuenta a la que llegó el dinero de un avance.
  final String? toAccountName;

  /// Tarjeta con la que se compró.
  final String cardId;
  final String cardName;

  /// Compra que generó el plan; `null` en un plan anterior a la app (D24).
  final String? transactionId;
  final LocalDate purchaseDate;

  /// Capital de las cuotas registradas (en un plan anterior, lo que faltaba
  /// por pagar al empezar).
  final Money total;

  /// Cuotas pagadas antes de usar la app (solo planes anteriores).
  final int priorPaidCount;

  /// Tasa cero, o la tasa y desde qué cuota.
  final InstallmentTerms terms;

  /// En qué total de Recurrentes suman sus cuotas (D68).
  final RecurringPriority priority;
  final String? description;
  final String? categoryName;
  final String? categoryEmoji;
  final List<InstallmentView> installments;

  /// Plan anterior a la app: su deuda ya está en la deuda inicial de la
  /// tarjeta y no tiene compra en el historial.
  bool get isLegacy => transactionId == null;

  int get count => priorPaidCount + installments.length;
  int get paidCount =>
      priorPaidCount + installments.where((i) => i.isPaid).length;
  bool get isCompleted => paidCount == count;

  Money get pendingPrincipal => installments
      .where((i) => !i.isPaid)
      .fold(Money.zero(total.currencyCode), (s, i) => s + i.principal);

  /// Intereses estimados de las cuotas que faltan.
  Money get pendingInterest => installments
      .where((i) => !i.isPaid)
      .fold(
        Money.zero(total.currencyCode),
        (s, i) => i.pendingInterest == null ? s : s + i.pendingInterest!,
      );

  /// Cuota desde la que se cobran intereses; `null` con tasa cero.
  InstallmentView? get interestStart => terms.isZero
      ? null
      : installments.where((i) => i.number >= terms.fromNumber).firstOrNull;

  InstallmentView? get nextPending =>
      installments.where((i) => !i.isPaid).firstOrNull;

  /// Lo que hay que pagar en la próxima cuota: capital y, si falta
  /// registrarlo, el interés estimado. Cero si ya está pagada.
  Money get nextAmount {
    final zero = Money.zero(total.currencyCode);
    final next = nextPending;
    return next == null
        ? zero
        : next.principal + (next.pendingInterest ?? zero);
  }

  String get title =>
      description ?? (isAdvance ? 'Avance' : categoryName ?? 'Compra');
}

abstract interface class CardRepository {
  /// Tarjetas (activas y archivadas) con deuda y cuotas pendientes, en vivo.
  Stream<List<CardSummary>> watchCards();

  /// Compras a cuotas de una tarjeta, o de todas (sin las compras
  /// eliminadas).
  Stream<List<InstallmentPlanView>> watchPlans([String? cardId]);

  Future<String> create(CardInput input);

  Future<void> update(String cardId, CardInput input);

  /// Registra un pago de tarjeta y marca como pagadas las cuotas indicadas.
  /// Si el pago se elimina, esas cuotas vuelven a estar pendientes.
  ///
  /// [interest]: intereses que cobró el banco por esas cuotas. Se registran
  /// aparte como cargo de la tarjeta (un gasto), antes del pago.
  Future<String> recordPayment(
    CardPaymentDraft draft, {
    Set<String> installmentIds = const {},
    Money? interest,
  });

  /// Cambia los intereses y la nota de una compra a cuotas. No toca el
  /// capital, ni los intereses ya registrados.
  Future<void> updatePlanTerms(String planId, InstallmentTerms terms);

  /// Marca las cuotas de una compra como esenciales o flexibles. Solo cambia
  /// en qué total de Recurrentes suman.
  Future<void> updatePlanPriority(String planId, RecurringPriority priority);

  /// Registra el calendario de una compra a cuotas anterior a la app (D24).
  /// No mueve dinero: esa deuda ya está en la deuda inicial de la tarjeta.
  Future<String> createLegacyPlan(LegacyPlanInput input);

  /// Elimina un plan anterior a la app (no afecta saldos).
  Future<void> deleteLegacyPlan(String planId);

  /// Para cuotas pagadas antes de usar la app o fuera de un pago registrado.
  Future<void> setInstallmentPaidManually(
    String installmentId, {
    required LocalDate? paidOn,
  });

  /// Registra un avance (D100), su plan de cuotas y su comisión, en una sola
  /// operación. Devuelve el id del avance.
  Future<String> recordCashAdvance(CashAdvanceInput input);

  /// Genera los cargos de cuota de manejo vencidos hasta [today]. Devuelve
  /// cuántos generó. Es idempotente: ejecutarlo dos veces no duplica cargos.
  Future<int> generateDueFees(LocalDate today);
}

/// Compra a cuotas hecha antes de usar la app (D24): "iba en la cuota 4 de
/// 12 y me faltan $800.000".
final class LegacyPlanInput {
  const LegacyPlanInput({
    required this.cardId,
    required this.description,
    required this.totalCount,
    required this.paidCount,
    required this.pending,
    required this.nextDue,
    this.purchaseDate,
    this.terms = InstallmentTerms.zero,
  });

  final String cardId;
  final String description;

  /// Número de cuotas de la compra.
  final int totalCount;

  /// Cuotas ya pagadas al empezar a usar la app.
  final int paidCount;

  /// Capital que faltaba por pagar.
  final Money pending;

  /// Vencimiento de la próxima cuota.
  final LocalDate nextDue;
  final LocalDate? purchaseDate;
  final InstallmentTerms terms;
}

import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../accounts/account.dart';
import '../ledger/transaction.dart';
import 'card_cycle.dart';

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
  const PendingInstallment({required this.dueDate, required this.principal});

  final LocalDate dueDate;
  final Money principal;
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
    this.fee,
  });

  final String name;
  final String? institution;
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
    this.paidByTransactionId,
    this.paidManuallyOn,
  });

  final String id;
  final int number;
  final LocalDate dueDate;
  final Money principal;

  /// Derivado: pagada a mano, o cubierta por un pago que no fue eliminado.
  final bool isPaid;
  final String? paidByTransactionId;
  final LocalDate? paidManuallyOn;
}

/// Compra a cuotas con su calendario.
final class InstallmentPlanView {
  const InstallmentPlanView({
    required this.id,
    required this.transactionId,
    required this.purchaseDate,
    required this.total,
    required this.installments,
    this.description,
    this.categoryName,
    this.categoryEmoji,
  });

  final String id;
  final String transactionId;
  final LocalDate purchaseDate;
  final Money total;
  final String? description;
  final String? categoryName;
  final String? categoryEmoji;
  final List<InstallmentView> installments;

  int get count => installments.length;
  int get paidCount => installments.where((i) => i.isPaid).length;
  bool get isCompleted => paidCount == count;

  Money get pendingPrincipal => installments
      .where((i) => !i.isPaid)
      .fold(Money.zero(total.currencyCode), (s, i) => s + i.principal);

  InstallmentView? get nextPending =>
      installments.where((i) => !i.isPaid).firstOrNull;

  String get title => description ?? categoryName ?? 'Compra';
}

abstract interface class CardRepository {
  /// Tarjetas (activas y archivadas) con deuda y cuotas pendientes, en vivo.
  Stream<List<CardSummary>> watchCards();

  /// Compras a cuotas de una tarjeta (sin las compras eliminadas).
  Stream<List<InstallmentPlanView>> watchPlans(String cardId);

  Future<String> create(CardInput input);

  Future<void> update(String cardId, CardInput input);

  /// Registra un pago de tarjeta y marca como pagadas las cuotas indicadas.
  /// Si el pago se elimina, esas cuotas vuelven a estar pendientes.
  Future<String> recordPayment(
    CardPaymentDraft draft, {
    Set<String> installmentIds = const {},
  });

  /// Para cuotas pagadas antes de usar la app o fuera de un pago registrado.
  Future<void> setInstallmentPaidManually(
    String installmentId, {
    required LocalDate? paidOn,
  });

  /// Genera los cargos de cuota de manejo vencidos hasta [today]. Devuelve
  /// cuántos generó. Es idempotente: ejecutarlo dos veces no duplica cargos.
  Future<int> generateDueFees(LocalDate today);
}

/// Atajo: ¿es esta cuenta una tarjeta?
extension AccountCardX on Account {
  bool get isCard => kind == AccountKind.creditCard;
}

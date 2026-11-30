import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../accounts/account.dart';
import '../errors.dart';
import '../ledger/transaction.dart';

/// Conciliación: el saldo de la app frente al saldo real (banco, extracto,
/// billetera) en una fecha. Los saldos tienen el signo de la cuenta: en una
/// tarjeta, negativo = deuda.
final class Reconciliation {
  const Reconciliation({
    required this.id,
    required this.accountId,
    required this.date,
    required this.appBalance,
    required this.realBalance,
    this.adjustmentId,
    this.adjustmentDeleted = false,
  });

  final String id;
  final String accountId;
  final LocalDate date;
  final Money appBalance;
  final Money realBalance;

  /// Ajuste que registró la diferencia (nulo si ya cuadraba).
  final String? adjustmentId;

  /// El ajuste se eliminó después: la cuenta ya no está cuadrada por él.
  final bool adjustmentDeleted;

  /// Real − app: lo que hubo que ajustar.
  Money get difference => realBalance - appBalance;

  bool get matched => difference.isZero;
}

/// Lo que el usuario informa al conciliar.
final class ReconciliationInput {
  const ReconciliationInput({
    required this.accountId,
    required this.date,
    required this.realBalance,
    this.reason,
  });

  final String accountId;
  final LocalDate date;

  /// Con el signo de la cuenta (ver [ReconciliationRules.balanceFromStatement]).
  final Money realBalance;

  /// Motivo de la diferencia (obligatorio si no cuadra).
  final String? reason;
}

abstract final class ReconciliationRules {
  /// Cuentas que se concilian: dinero disponible y tarjetas de crédito.
  static bool canReconcile(Account account) =>
      account.group == AccountGroup.available ||
      account.kind == AccountKind.creditCard;

  /// El banco muestra la deuda de una tarjeta como un número positivo; en la
  /// app, la deuda es el saldo negativo de la tarjeta.
  static Money balanceFromStatement(Account account, Money statement) =>
      account.kind == AccountKind.creditCard ? -statement : statement;

  /// Inverso de [balanceFromStatement]: lo que se le muestra al usuario.
  static Money statementFromBalance(Account account, Money balance) =>
      account.kind == AccountKind.creditCard ? -balance : balance;

  /// Saldo de la cuenta al final de [date]: saldo inicial + partidas de
  /// operaciones con fecha hasta [date] (incluida).
  static Money balanceAt(
    Account account,
    Iterable<({LocalDate date, Entry entry})> entries,
    LocalDate date,
  ) {
    var balance = account.openingBalance;
    for (final e in entries) {
      if (e.entry.accountId == account.id && !e.date.isAfter(date)) {
        balance += e.entry.amount;
      }
    }
    return balance;
  }

  /// Ajuste que deja la cuenta con [realBalance], o `null` si ya cuadra. El
  /// saldo nunca se edita: la diferencia queda registrada con su motivo.
  static AdjustmentDraft? adjustmentFor({
    required Account account,
    required LocalDate date,
    required Money appBalance,
    required Money realBalance,
    String? reason,
  }) {
    if (!canReconcile(account)) {
      throw DomainException(
        'Solo se concilian cuentas de dinero disponible y tarjetas de '
        'crédito ("${account.name}" es ${account.kind.label.toLowerCase()}).',
      );
    }
    if (realBalance.currencyCode != account.currencyCode) {
      throw DomainException(
        'El saldo real debe estar en ${account.currencyCode}, la moneda de '
        '"${account.name}".',
      );
    }
    final difference = realBalance - appBalance;
    if (difference.isZero) return null;
    final text = reason?.trim() ?? '';
    if (text.isEmpty) {
      throw const DomainException(
        'Escribe el motivo de la diferencia (p. ej. "comisión no '
        'registrada"): el ajuste queda en el historial.',
      );
    }
    return AdjustmentDraft(
      date: date,
      amount: difference.abs(),
      accountId: account.id,
      increase: difference.isPositive,
      reason: text,
    );
  }
}

abstract interface class ReconciliationRepository {
  /// Saldo de la cuenta al final de [date] (ver
  /// [ReconciliationRules.balanceAt]).
  Future<Money> balanceAt(String accountId, LocalDate date);

  /// Compara y, si no cuadra, registra el ajuste. Todo en una transacción.
  Future<Reconciliation> reconcile(ReconciliationInput input);

  /// Conciliaciones, de la más reciente a la más antigua.
  Stream<List<Reconciliation>> watchAll();
}

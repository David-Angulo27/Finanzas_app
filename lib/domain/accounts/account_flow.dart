import '../../core/money/money.dart';
import '../../core/year_month.dart';
import '../ledger/transaction.dart';
import '../reports/reports.dart';

/// Lo que movió una cuenta en un mes (D90).
///
/// [inflow] y [outflow] salen de las partidas de la cuenta: cuadran con su
/// saldo (saldo al empezar el mes + entró − salió = saldo al terminarlo).
/// [income] y [spending] son los de Informes (`ReportRules`): un gasto
/// compartido cuenta solo mi parte y una cuota de préstamo solo sus
/// intereses y seguro, aunque de la cuenta haya salido todo.
final class AccountMonthFlow {
  const AccountMonthFlow({
    required this.inflow,
    required this.outflow,
    required this.income,
    required this.spending,
  });

  /// Todo lo que entró, en positivo.
  final Money inflow;

  /// Todo lo que salió, en positivo.
  final Money outflow;

  /// De eso, ingresos.
  final Money income;

  /// De eso, gastos. Negativo si las devoluciones superan los gastos.
  final Money spending;

  /// Cuánto cambió el saldo.
  Money get net => inflow - outflow;
}

/// Qué movimientos de la cuenta se muestran.
enum AccountMovementFilter {
  all('Todos'),
  inflow('Entradas'),
  outflow('Salidas');

  const AccountMovementFilter(this.label);

  final String label;
}

abstract final class AccountFlowRules {
  /// Cuánto movió [t] la cuenta: la suma de sus partidas en ella (positivo si
  /// entró dinero), o `null` si no la toca.
  static Money? movementOf(TransactionView t, String accountId) {
    Money? total;
    for (final l in t.lines) {
      if (l.accountId != accountId) continue;
      total = total == null ? l.amount : total + l.amount;
    }
    return total;
  }

  static bool matches(
    TransactionView t,
    String accountId,
    AccountMovementFilter filter,
  ) {
    final movement = movementOf(t, accountId);
    if (movement == null) return false;
    return switch (filter) {
      AccountMovementFilter.all => true,
      AccountMovementFilter.inflow => movement.isPositive,
      AccountMovementFilter.outflow => movement.isNegative,
    };
  }

  /// Entradas, salidas, ingresos y gastos de la cuenta en [month]. Solo en
  /// [currencyCode], la de la cuenta: nunca se mezclan monedas.
  static AccountMonthFlow monthOf(
    Iterable<TransactionView> txs, {
    required String accountId,
    required String currencyCode,
    required YearMonth month,
  }) {
    var inflow = Money.zero(currencyCode);
    var outflow = Money.zero(currencyCode);
    var income = Money.zero(currencyCode);
    var spending = Money.zero(currencyCode);
    for (final t in txs) {
      if (!month.contains(t.date)) continue;
      final movement = movementOf(t, accountId);
      if (movement == null || movement.currencyCode != currencyCode) continue;
      if (movement.isPositive) inflow += movement;
      if (movement.isNegative) outflow -= movement;
      if (t.currencyCode != currencyCode) continue;
      if (ReportRules.incomeOf(t) case final i?) income += i;
      if (ReportRules.spendingOf(t) case final s?) spending += s;
    }
    return AccountMonthFlow(
      inflow: inflow,
      outflow: outflow,
      income: income,
      spending: spending,
    );
  }
}

import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../ledger/gmf.dart';
import '../ledger/transaction.dart';
import '../ledger/transaction_filter.dart';
import '../reports/reports.dart';

/// Un gasto de la lista del widget.
final class TodayExpense {
  const TodayExpense(this.name, this.amount);

  final String name;

  /// Lo que de verdad se gastó: en un gasto compartido, solo mi parte.
  final Money amount;
}

/// Los gastos de un día (D71), del más reciente al más antiguo.
///
/// Son los mismos que cuentan como gasto en los informes
/// ([ReportRules.spendingOf]). Lo que está por confirmar no es un movimiento
/// todavía, así que no aparece.
final class TodaySpending {
  const TodaySpending._(this.expenses, this.totals);

  /// [transactions] viene del más reciente al más antiguo.
  factory TodaySpending.of(
    Iterable<TransactionView> transactions,
    LocalDate day, {
    required String mainCurrency,
  }) {
    final expenses = <TodayExpense>[];
    final totals = <String, Money>{};
    for (final t in TransactionFilter(from: day, to: day).apply(transactions)) {
      // Una devolución no es un gasto: resta del suyo.
      if (t.type == TransactionType.refund) continue;
      var amount = ReportRules.spendingOf(t);
      if (amount == null) continue;
      if (t.refunded case final refunded?) amount -= refunded;
      if (!amount.isPositive) continue;
      // De un ingreso o una transferencia solo es gasto el cuatro por mil.
      final onlyGmf =
          t.type == TransactionType.income ||
          t.type == TransactionType.transfer;
      expenses.add(
        TodayExpense(onlyGmf ? '${Gmf.label} · ${t.title}' : t.title, amount),
      );
      final code = amount.currencyCode;
      totals[code] = (totals[code] ?? Money.zero(code)) + amount;
    }
    return TodaySpending._(
      expenses,
      [
        totals.remove(mainCurrency) ??
            (totals.isEmpty ? Money.zero(mainCurrency) : null),
        ...totals.values,
      ].nonNulls.toList(),
    );
  }

  final List<TodayExpense> expenses;

  /// El total de cada moneda, primero la principal: nunca se suman monedas
  /// distintas.
  final List<Money> totals;

  bool get isEmpty => expenses.isEmpty;
}

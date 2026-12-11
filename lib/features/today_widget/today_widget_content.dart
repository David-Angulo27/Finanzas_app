import 'dart:convert';

import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/today/today_spending.dart';

/// Lo que muestra el widget, ya escrito: Kotlin no sabe de dinero.
///
/// Va por fecha, para que a medianoche el widget cambie de día sin abrir la
/// app; los días siguientes cubren los gastos registrados con fecha futura.
abstract final class TodayWidgetContent {
  /// Cuántos gastos caben en la lista.
  static const rows = 3;

  static const _days = 7;
  static const _hidden = '••••';

  static String build(
    Iterable<TransactionView> transactions, {
    required LocalDate today,
    required String mainCurrency,
    required bool hideAmounts,
  }) {
    String money(Money m) => hideAmounts ? _hidden : MoneyFormatter.format(m);
    final days = <String, Object>{};
    for (var i = 0; i < _days; i++) {
      final day = today.addDays(i);
      final spending = TodaySpending.of(
        transactions,
        day,
        mainCurrency: mainCurrency,
      );
      if (spending.isEmpty) continue;
      days[day.toIso()] = {
        'count': spending.expenses.length,
        'total': hideAmounts
            ? _hidden
            : spending.totals.map(MoneyFormatter.format).join(' + '),
        'rows': [
          for (final e in spending.expenses.take(rows))
            {'name': e.name, 'amount': money(e.amount)},
        ],
      };
    }
    return jsonEncode({
      'zero': MoneyFormatter.format(Money.zero(mainCurrency)),
      'days': days,
    });
  }
}

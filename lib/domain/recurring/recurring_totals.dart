import '../../core/money/money.dart';
import '../cards/card.dart';
import '../ledger/transaction.dart';
import 'recurring.dart';

/// Cuota de manejo de una tarjeta vista como gasto recurrente (D61). No es
/// una regla: se deriva de la tarjeta, que sigue siendo la que genera los
/// cargos. Siempre es esencial.
final class CardFeeCommitment {
  const CardFeeCommitment({
    required this.cardId,
    required this.cardName,
    required this.fee,
  });

  final String cardId;
  final String cardName;
  final HandlingFee fee;

  RecurringPriority get priority => RecurringPriority.essential;
}

/// Totales de los gastos recurrentes en una moneda, como equivalente
/// mensual. Monedas distintas nunca se suman entre sí.
final class RecurringTotals {
  const RecurringTotals({required this.essential, required this.flexible});

  final Money essential;
  final Money flexible;

  String get currencyCode => essential.currencyCode;

  /// Esenciales + flexibles (la suma exacta de lo que se muestra).
  Money get total => essential + flexible;
}

abstract final class RecurringTotalsRules {
  /// Cuotas de manejo vigentes: tarjetas no archivadas con la cuota activa.
  static List<CardFeeCommitment> cardFees(Iterable<CardSummary> cards) => [
    for (final c in cards)
      if (!c.account.isArchived && c.details.fee != null)
        CardFeeCommitment(
          cardId: c.account.id,
          cardName: c.account.name,
          fee: c.details.fee!,
        ),
  ];

  /// Gastos recurrentes que cuentan: reglas de gasto activas (ni en pausa ni
  /// terminadas). Ingresos y transferencias no son gastos.
  static bool counts(RecurringRule rule) =>
      rule.isActive && rule.type == TransactionType.expense;

  /// Equivalente mensual de los gastos recurrentes, por moneda (en orden de
  /// aparición). Cada regla y cada cuota de manejo cuenta una sola vez; una
  /// semanal pesa 52/12 de su importe y una anual 1/12.
  ///
  /// Se suma el costo anual exacto (entero) y se divide entre 12 una sola
  /// vez por grupo, redondeando a la unidad mínima más cercana.
  static List<RecurringTotals> monthly({
    required Iterable<RecurringRule> rules,
    required Iterable<CardSummary> cards,
  }) {
    // moneda → [anual esencial, anual flexible]
    final yearly = <String, List<int>>{};
    void add(Money amount, int perYear, RecurringPriority priority) {
      final sums = yearly.putIfAbsent(amount.currencyCode, () => [0, 0]);
      sums[priority.index] += amount.minor * perYear;
    }

    for (final r in rules) {
      if (counts(r)) add(r.amount, r.frequency.perYear, r.priority);
    }
    for (final f in cardFees(cards)) {
      add(f.fee.amount, 12 ~/ f.fee.frequency.months, f.priority);
    }
    int perMonth(int annual) => (annual + 6) ~/ 12;
    return [
      for (final MapEntry(key: code, value: sums) in yearly.entries)
        RecurringTotals(
          essential: Money(
            perMonth(sums[RecurringPriority.essential.index]),
            code,
          ),
          flexible: Money(
            perMonth(sums[RecurringPriority.flexible.index]),
            code,
          ),
        ),
    ];
  }
}

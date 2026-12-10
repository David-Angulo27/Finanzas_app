import '../../core/money/money.dart';
import '../cards/card.dart';
import '../ledger/transaction.dart';
import '../loans/loan.dart';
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

/// Lo que hay que tener listo cada mes en una moneda: los gastos recurrentes
/// como equivalente mensual y las cuotas de compras y préstamos (D68). Monedas distintas nunca se
/// suman entre sí.
final class RecurringTotals {
  const RecurringTotals({
    required this.essential,
    required this.flexible,
    required this.installments,
    required this.loans,
  });

  final Money essential;
  final Money flexible;

  /// Qué parte del total son cuotas de compras con tarjeta. No son un gasto
  /// nuevo: la compra ya se contó completa el día que se hizo.
  final Money installments;

  /// Qué parte son cuotas de préstamos. De ellas, solo los intereses y el
  /// seguro son gasto.
  final Money loans;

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

  /// Compras a cuotas sin terminar de pagar, la que vence primero de primera.
  /// Las de una tarjeta que ya no debe nada no cuentan: se pagó todo, aunque
  /// sus cuotas no se hayan marcado.
  static List<InstallmentPlanView> pendingPlans(
    Iterable<InstallmentPlanView> plans,
    Iterable<CardSummary> cards,
  ) {
    final owing = {
      for (final c in cards)
        if (c.debt.isPositive) c.account.id,
    };
    return [
      for (final p in plans)
        if (p.nextPending != null && owing.contains(p.cardId)) p,
    ]..sort((a, b) {
      final byDate = a.nextPending!.dueDate.compareTo(b.nextPending!.dueDate);
      return byDate != 0 ? byDate : a.title.compareTo(b.title);
    });
  }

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
  ///
  /// De cada compra a cuotas de [plans] (ver [pendingPlans]) cuenta su próxima
  /// cuota, como esencial o flexible según se haya marcado. Igual de cada
  /// préstamo de [loans] que se siga pagando.
  static List<RecurringTotals> monthly({
    required Iterable<RecurringRule> rules,
    required Iterable<CardSummary> cards,
    Iterable<InstallmentPlanView> plans = const [],
    Iterable<Loan> loans = const [],
  }) {
    // moneda → [cuotas esenciales, cuotas flexibles]
    final installments = <String, List<int>>{};
    final loanSums = <String, List<int>>{};
    void addNext(
      Map<String, List<int>> target,
      Money amount,
      RecurringPriority priority,
    ) {
      final sums = target.putIfAbsent(amount.currencyCode, () => [0, 0]);
      sums[priority.index] += amount.minor;
    }

    for (final p in plans) {
      addNext(installments, p.nextAmount, p.priority);
    }
    for (final l in LoanRules.active(loans)) {
      addNext(loanSums, l.next!.total, l.priority);
    }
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
    Money sum(String code, RecurringPriority priority) => Money(
      ((yearly[code]?[priority.index] ?? 0) + 6) ~/ 12 +
          (installments[code]?[priority.index] ?? 0) +
          (loanSums[code]?[priority.index] ?? 0),
      code,
    );
    Money all(Map<String, List<int>> sums, String code) =>
        Money((sums[code] ?? const <int>[]).fold(0, (a, b) => a + b), code);
    return [
      for (final code in {
        ...yearly.keys,
        ...installments.keys,
        ...loanSums.keys,
      })
        RecurringTotals(
          essential: sum(code, RecurringPriority.essential),
          flexible: sum(code, RecurringPriority.flexible),
          installments: all(installments, code),
          loans: all(loanSums, code),
        ),
    ];
  }
}

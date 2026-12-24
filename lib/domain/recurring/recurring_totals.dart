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

/// Lo que se le cobra cada mes a una cuenta, una tarjeta débito o una
/// tarjeta de crédito (D104).
final class RecurringPayer {
  const RecurringPayer({
    required this.accountId,
    required this.name,
    required this.monthly,
    required this.count,
    this.debitCardId,
  });

  /// La cuenta o la tarjeta de crédito que paga.
  final String accountId;

  /// Si se cobra con una tarjeta débito de [accountId].
  final String? debitCardId;

  /// "Bancolombia", "Débito Bancolombia ••1234" o "Visa ••5678".
  final String name;

  /// Equivalente mensual, en la moneda de quien paga.
  final Money monthly;

  /// Cuántos compromisos suma.
  final int count;
}

abstract final class RecurringTotalsRules {
  /// Lo que se va al mes por cuenta y por tarjeta (D104), de más a menos:
  /// los gastos recurrentes activos (en la cuenta, o en su tarjeta débito si
  /// se cobran con ella), las cuotas de manejo y la próxima cuota de cada
  /// compra de [plans], en su tarjeta de crédito.
  ///
  /// Los préstamos no entran: cada cuota se paga desde la cuenta que se elija
  /// ese día. Como en [monthly], lo semanal o anual se pasa a su equivalente
  /// en un mes, redondeando una sola vez por grupo.
  static List<RecurringPayer> byPayer({
    required Iterable<RecurringRule> rules,
    required Iterable<CardSummary> cards,
    Iterable<InstallmentPlanView> plans = const [],
  }) {
    final groups = <String, _PayerSum>{};
    void add({
      required String accountId,
      required String? cardId,
      required String name,
      required Money amount,
      int yearly = 0,
      int monthly = 0,
    }) {
      final g = groups.putIfAbsent(
        '${cardId ?? accountId}/${amount.currencyCode}',
        () => _PayerSum(accountId, cardId, name, amount.currencyCode),
      );
      g.yearly += yearly;
      g.monthly += monthly;
      g.count++;
    }

    for (final r in rules) {
      if (!counts(r)) continue;
      add(
        accountId: r.accountId,
        cardId: r.debitCardId,
        name: r.debitCardLabel ?? r.accountName ?? r.title,
        amount: r.amount,
        yearly: r.amount.minor * r.frequency.perYear,
      );
    }
    for (final f in cardFees(cards)) {
      add(
        accountId: f.cardId,
        cardId: null,
        name: f.cardName,
        amount: f.fee.amount,
        yearly: f.fee.amount.minor * (12 ~/ f.fee.frequency.months),
      );
    }
    for (final p in plans) {
      add(
        accountId: p.cardId,
        cardId: null,
        name: p.cardName,
        amount: p.nextAmount,
        monthly: p.nextAmount.minor,
      );
    }
    return [
      for (final g in groups.values)
        RecurringPayer(
          accountId: g.accountId,
          debitCardId: g.cardId,
          name: g.name,
          monthly: Money((g.yearly + 6) ~/ 12 + g.monthly, g.code),
          count: g.count,
        ),
    ]..sort((a, b) {
      final byAmount = b.monthly.minor.compareTo(a.monthly.minor);
      return byAmount != 0 ? byAmount : a.name.compareTo(b.name);
    });
  }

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

/// Suma de un grupo de [RecurringTotalsRules.byPayer].
final class _PayerSum {
  _PayerSum(this.accountId, this.cardId, this.name, this.code);

  final String accountId;
  final String? cardId;
  final String name;
  final String code;
  int yearly = 0;
  int monthly = 0;
  int count = 0;
}

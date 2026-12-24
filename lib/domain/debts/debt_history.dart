import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../ledger/transaction.dart';
import 'debt.dart';

/// Qué pasó en una deuda con una persona (D105).
enum DebtEventKind {
  /// La deuda ya existía al registrarla: no movió dinero.
  existing,

  /// El préstamo con el que nació la deuda.
  lent,

  /// Un préstamo más sobre la misma deuda.
  lentMore,

  /// Un pago, total o parcial.
  payment,

  /// La parte de una persona en un gasto compartido (D40).
  shared,

  /// Otro movimiento que tocó la deuda.
  other,
}

/// Un paso del historial de una deuda.
final class DebtEvent {
  const DebtEvent({
    required this.kind,
    required this.date,
    required this.amount,
    this.transactionId,
    this.accountName,
    this.accountAmount,
    this.concept,
  });

  final DebtEventKind kind;
  final LocalDate date;

  /// Cuánto cambió la deuda, en positivo y en su moneda.
  final Money amount;

  /// El movimiento, si lo hay (la deuda que ya existía no tiene).
  final String? transactionId;

  /// La cuenta de donde salió o a donde entró el dinero, si se movió.
  final String? accountName;

  /// Lo que se movió en esa cuenta, solo si es de otra moneda.
  final Money? accountAmount;

  /// El concepto del gasto compartido o del movimiento.
  final String? concept;
}

/// Cómo nació una deuda.
enum DebtOriginKind {
  /// Salió de (o entró a) una cuenta propia.
  moved,

  /// Ya existía: se registró sin mover dinero.
  existing,

  /// Es la parte de alguien en un gasto compartido.
  shared,

  /// No se sabe (p. ej. se eliminó el movimiento que la originó).
  unknown,
}

/// El origen y el historial de una deuda, del más antiguo al más reciente.
final class DebtHistory {
  const DebtHistory({required this.origin, required this.events});

  /// El primer paso, o `null` si no queda ninguno.
  final DebtEvent? origin;
  final List<DebtEvent> events;

  DebtOriginKind get originKind => switch (origin?.kind) {
    DebtEventKind.existing => DebtOriginKind.existing,
    DebtEventKind.lent || DebtEventKind.lentMore => DebtOriginKind.moved,
    DebtEventKind.shared => DebtOriginKind.shared,
    _ => DebtOriginKind.unknown,
  };

  /// Cuentas propias por donde pasó el dinero de esta deuda, sin repetir.
  List<String> get accounts => [
    ...{for (final e in events) ?e.accountName},
  ];
}

/// Arma el historial de una deuda a partir de sus movimientos (D105). Solo
/// lee: no cambia saldos. Los pagos suman lo mismo que [Debt.paid] y lo demás
/// suma lo mismo que lo prestado, porque salen de las mismas partidas.
abstract final class DebtHistoryRules {
  static DebtHistory of(Debt debt, Iterable<TransactionView> movements) {
    final events = <DebtEvent>[];
    final opening = debt.account.openingBalance;
    if (!opening.isZero) {
      events.add(
        DebtEvent(
          kind: DebtEventKind.existing,
          date: debt.account.openingDate,
          amount: opening.abs(),
        ),
      );
    }

    final mine = <(TransactionView, TransactionLine)>[
      for (final tx in movements)
        for (final line in tx.lines)
          if (line.accountId == debt.id) (tx, line),
    ];
    // Del más antiguo al más reciente; en el mismo día, el préstamo primero.
    _stableSort(mine, (a, b) {
      final byDate = a.$1.date.compareTo(b.$1.date);
      if (byDate != 0) return byDate;
      return _rank(a.$1.type).compareTo(_rank(b.$1.type));
    });

    var lent = events.isNotEmpty;
    for (final (tx, line) in mine) {
      final kind = switch (tx.type) {
        TransactionType.loan =>
          lent ? DebtEventKind.lentMore : DebtEventKind.lent,
        TransactionType.debtPayment => DebtEventKind.payment,
        TransactionType.sharedExpense => DebtEventKind.shared,
        _ => DebtEventKind.other,
      };
      if (kind != DebtEventKind.payment) lent = true;
      final other = tx.lines
          .where((l) => l.accountId != debt.id && !l.isPersonDebt)
          .firstOrNull;
      final otherAmount = other?.amount.abs();
      events.add(
        DebtEvent(
          kind: kind,
          date: tx.date,
          amount: line.amount.abs(),
          transactionId: tx.id,
          accountName: other?.accountName,
          accountAmount:
              otherAmount != null &&
                  otherAmount.currencyCode != line.amount.currencyCode
              ? otherAmount
              : null,
          concept: switch (kind) {
            DebtEventKind.shared || DebtEventKind.other => tx.title,
            _ => null,
          },
        ),
      );
    }
    return DebtHistory(origin: events.firstOrNull, events: events);
  }

  static int _rank(TransactionType type) => switch (type) {
    TransactionType.loan || TransactionType.sharedExpense => 0,
    TransactionType.debtPayment => 2,
    _ => 1,
  };

  /// Ordena sin cambiar el orden de los iguales (el de la lista recibida).
  static void _stableSort<T>(List<T> list, int Function(T, T) compare) {
    if (list.length < 2) return;
    final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
    indexed.sort((a, b) {
      final c = compare(a.$2, b.$2);
      return c != 0 ? c : a.$1.compareTo(b.$1);
    });
    for (var i = 0; i < list.length; i++) {
      list[i] = indexed[i].$2;
    }
  }
}

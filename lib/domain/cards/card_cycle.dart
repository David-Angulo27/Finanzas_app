import '../../core/local_date.dart';

/// Calendario de una tarjeta de crédito: día de corte y día de pago.
///
/// Los días se ajustan a la duración del mes: un corte el día 31 cae el 30 en
/// abril y el 28 (o 29) en febrero.
final class CardCycle {
  CardCycle({required this.statementDay, required this.dueDay}) {
    if (statementDay < 1 || statementDay > 31 || dueDay < 1 || dueDay > 31) {
      throw ArgumentError('Los días de corte y pago deben estar entre 1 y 31');
    }
  }

  final int statementDay;
  final int dueDay;

  /// Corte que incluye una compra hecha en [date] (el mismo día del corte
  /// entra en ese corte).
  LocalDate statementFor(LocalDate date) {
    final thisMonth = clampDay(date.year, date.month, statementDay);
    return date.isAfter(thisMonth)
        ? clampDay(date.year, date.month + 1, statementDay)
        : thisMonth;
  }

  /// Primera fecha de pago posterior a un corte.
  LocalDate dueAfterStatement(LocalDate statement) {
    final sameMonth = clampDay(statement.year, statement.month, dueDay);
    return sameMonth.isAfter(statement)
        ? sameMonth
        : clampDay(statement.year, statement.month + 1, dueDay);
  }

  /// Fecha en que vence la primera cuota de una compra hecha en [purchase].
  LocalDate firstDueFor(LocalDate purchase) =>
      dueAfterStatement(statementFor(purchase));

  /// Próxima fecha límite de pago desde [today] (incluido).
  LocalDate nextDueFrom(LocalDate today) {
    final thisMonth = clampDay(today.year, today.month, dueDay);
    return thisMonth.isBefore(today)
        ? clampDay(today.year, today.month + 1, dueDay)
        : thisMonth;
  }

  /// La misma fecha de pago [months] meses después de [from].
  LocalDate addMonths(LocalDate from, int months) =>
      clampDay(from.year, from.month + months, dueDay);

  /// Fecha con el día limitado al último día del mes. [month] puede
  /// desbordar (13 = enero del año siguiente).
  static LocalDate clampDay(int year, int month, int day) {
    final normalized = DateTime.utc(year, month);
    final lastDay = DateTime.utc(normalized.year, normalized.month + 1, 0).day;
    return LocalDate(
      normalized.year,
      normalized.month,
      day > lastDay ? lastDay : day,
    );
  }
}

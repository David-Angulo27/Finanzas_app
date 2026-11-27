import 'local_date.dart';

/// Un mes de calendario (periodo de presupuestos e informes).
final class YearMonth implements Comparable<YearMonth> {
  YearMonth(int year, int month)
    : year = DateTime.utc(year, month).year,
      month = DateTime.utc(year, month).month;

  factory YearMonth.of(LocalDate date) => YearMonth(date.year, date.month);

  final int year;
  final int month;

  LocalDate get first => LocalDate(year, month, 1);
  LocalDate get last =>
      LocalDate.fromDateTime(DateTime.utc(year, month + 1, 0));
  int get length => last.day;

  bool contains(LocalDate date) => date.year == year && date.month == month;

  YearMonth get previous => YearMonth(year, month - 1);
  YearMonth get next => YearMonth(year, month + 1);

  /// Días que quedan del mes contando [today]. 0 si [today] no está en él.
  int daysLeftFrom(LocalDate today) =>
      contains(today) ? length - today.day + 1 : 0;

  /// `2026-11`
  String toIso() => '$year-${month.toString().padLeft(2, '0')}';

  @override
  int compareTo(YearMonth other) => toIso().compareTo(other.toIso());

  @override
  bool operator ==(Object other) =>
      other is YearMonth && other.year == year && other.month == month;

  @override
  int get hashCode => Object.hash(year, month);

  @override
  String toString() => toIso();
}

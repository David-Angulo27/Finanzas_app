import 'local_date.dart';
import 'year_month.dart';

/// Textos de fecha en español, sin depender de datos de localización.
abstract final class DateLabels {
  static const _months = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];

  static const _weekdays = [
    'lunes',
    'martes',
    'miércoles',
    'jueves',
    'viernes',
    'sábado',
    'domingo',
  ];

  /// "Hoy", "Ayer", "26 nov" (este año) o "26 nov 2025".
  static String short(LocalDate date, {required LocalDate today}) {
    if (date == today) return 'Hoy';
    if (date == today.addDays(-1)) return 'Ayer';
    final base = '${date.day} ${_months[date.month - 1]}';
    return date.year == today.year ? base : '$base ${date.year}';
  }

  /// Encabezado de grupo: "Hoy", "Ayer", "Martes 24 nov", "24 nov 2025".
  static String header(LocalDate date, {required LocalDate today}) {
    if (date == today || date == today.addDays(-1)) {
      return short(date, today: today);
    }
    final weekday = _weekdays[date.toDateTime().weekday - 1];
    final label = short(date, today: today);
    final withDay = date.year == today.year ? '$weekday $label' : label;
    return withDay[0].toUpperCase() + withDay.substring(1);
  }

  static const _monthNames = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  /// "nov" (o "nov 26" si [withYear]), para ejes de gráficos.
  static String monthShort(YearMonth month, {bool withYear = false}) {
    final name = _months[month.month - 1];
    return withYear
        ? '$name ${(month.year % 100).toString().padLeft(2, '0')}'
        : name;
  }

  /// "Noviembre 2026".
  static String monthYear(YearMonth month) =>
      '${_monthNames[month.month - 1]} ${month.year}';

  /// Fecha completa, sin "Hoy" ni "Ayer": "26 nov 2026". Para lo que otra
  /// persona lee después.
  static String full(LocalDate date) =>
      '${date.day} ${_months[date.month - 1]} ${date.year}';

  /// Fecha para tablas y exportaciones: 26/11/2026.
  static String numeric(LocalDate date) =>
      '${date.day.toString().padLeft(2, '0')}/'
      '${date.month.toString().padLeft(2, '0')}/${date.year}';

  /// Fecha y hora: "30 nov 2026, 15:20".
  static String dateTime(DateTime t) =>
      '${t.day} ${_months[t.month - 1]} ${t.year}, '
      '${t.hour.toString().padLeft(2, '0')}:'
      '${t.minute.toString().padLeft(2, '0')}';
}

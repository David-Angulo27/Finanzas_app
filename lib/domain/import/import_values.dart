import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../core/money/money.dart';

/// Orden de día y mes en fechas con barras: en Colombia, día/mes/año.
enum DateOrder {
  dayMonth('Día/mes/año (26/11/2026)'),
  monthDay('Mes/día/año (11/26/2026)');

  const DateOrder(this.label);

  final String label;
}

/// Interpreta valores escritos de muchas formas en archivos de Excel, CSV o
/// extractos bancarios. Nunca adivina en silencio: si no está seguro,
/// devuelve `null` y la fila se marca con error.
abstract final class ImportValues {
  static final _iso = RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})');
  static final _slashed = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2,4})');
  static final _serial = RegExp(r'^\d{5}(\.\d+)?$');

  /// "2026-11-26", "26/11/2026", "26-11-26", "26/11/2026 08:30" o un número
  /// de serie de Excel (46352).
  static LocalDate? date(String raw, {DateOrder order = DateOrder.dayMonth}) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    if (_serial.hasMatch(text)) {
      final serial = int.parse(text.split('.').first);
      // Rango razonable: 1950–2100.
      if (serial < 18264 || serial > 73051) return null;
      final d = DateTime.utc(1899, 12, 30).add(Duration(days: serial));
      return LocalDate(d.year, d.month, d.day);
    }
    if (_iso.firstMatch(text) case final m?) {
      return _build(
        int.parse(m.group(1)!),
        int.parse(m.group(2)!),
        int.parse(m.group(3)!),
      );
    }
    if (_slashed.firstMatch(text) case final m?) {
      final a = int.parse(m.group(1)!);
      final b = int.parse(m.group(2)!);
      var year = int.parse(m.group(3)!);
      if (m.group(3)!.length == 2) year += 2000;
      if (m.group(3)!.length == 3) return null;
      final (day, month) = order == DateOrder.dayMonth ? (a, b) : (b, a);
      return _build(year, month, day);
    }
    return null;
  }

  static LocalDate? _build(int year, int month, int day) {
    if (month < 1 || month > 12 || day < 1 || year < 1950 || year > 2100) {
      return null;
    }
    final d = DateTime(year, month, day);
    // DateTime "corrige" 31/02 a marzo: eso es un error, no una fecha.
    if (d.month != month || d.day != day) return null;
    return LocalDate(year, month, day);
  }

  /// Importe con signo en unidades mínimas de [currency]. Acepta
  /// "$25.000", "25000", "-25.000,50", "25,000.50", "(25.000)", "25.000 COP",
  /// "1.234.567". Devuelve `null` si es ambiguo o no es un número.
  static Money? amount(String raw, Currency currency) {
    var text = raw.trim().replaceAll(' ', ' ');
    if (text.isEmpty) return null;
    var negative = false;
    if (text.startsWith('(') && text.endsWith(')')) {
      negative = true;
      text = text.substring(1, text.length - 1);
    }
    text = text.replaceAll(RegExp(r'[A-Za-z$€£¥\s]'), '').replaceAll('−', '-');
    if (text.startsWith('-')) {
      negative = !negative;
      text = text.substring(1);
    } else if (text.endsWith('-')) {
      negative = !negative;
      text = text.substring(0, text.length - 1);
    } else if (text.startsWith('+')) {
      text = text.substring(1);
    }
    if (text.isEmpty || !RegExp(r'^[\d.,]+$').hasMatch(text)) return null;

    final decimalSep = _decimalSeparator(text);
    if (decimalSep == '?') return null;
    final groupSep = decimalSep == ',' ? '.' : ',';
    final ungrouped = text.replaceAll(groupSep, '');
    final parts = decimalSep == null
        ? [ungrouped]
        : ungrouped.split(decimalSep);
    if (parts.length > 2 || parts.first.isEmpty) return null;
    final whole = parts.first;
    final fraction = parts.length == 2 ? parts[1] : '';
    if (fraction.length > currency.minorUnits) {
      // Más decimales de los que maneja la moneda: no se redondea a ciegas.
      final extra = fraction.substring(currency.minorUnits);
      if (extra.replaceAll('0', '').isNotEmpty) return null;
    }
    final padded = fraction
        .padRight(currency.minorUnits, '0')
        .substring(0, currency.minorUnits);
    final minor = int.tryParse('$whole$padded');
    if (minor == null) return null;
    return Money(negative ? -minor : minor, currency.code);
  }

  /// "." o "," según cuál sea el separador decimal; `null` si no hay; "?" si
  /// es ambiguo.
  static String? _decimalSeparator(String text) {
    final lastDot = text.lastIndexOf('.');
    final lastComma = text.lastIndexOf(',');
    if (lastDot >= 0 && lastComma >= 0) {
      return lastDot > lastComma ? '.' : ',';
    }
    final sep = lastDot >= 0 ? '.' : (lastComma >= 0 ? ',' : null);
    if (sep == null) return null;
    final count = sep.allMatches(text).length;
    final after = text.length - text.lastIndexOf(sep) - 1;
    // Varias veces ("1.234.567") o seguido de 3 cifras ("25.000"): miles.
    if (count > 1) return after == 3 ? (sep == '.' ? ',' : '.') : '?';
    if (after == 3) return sep == '.' ? ',' : '.';
    return sep;
  }
}

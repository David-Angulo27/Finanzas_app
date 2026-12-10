import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import '../import/import_values.dart';
import 'capture_text.dart';

/// Busca importes, tarjetas, fechas y comercios en un mensaje ya limpio.
abstract final class FieldFinders {
  // ----------------------------------------------------------- importes

  static final _amount = RegExp(
    // $45.900 · US$ 12.99 · COP 45,900.00
    r"(?<pre>US\$|USD\s?\$?|COP\s?\$?|EUR|€|\$)\s?(?<a>\d(?:[\d.,']*\d)?)"
    // 45.900 COP · 45900 pesos
    r"|(?<![\w*•.,/:-])(?<b>\d(?:[\d.,']*\d)?)\s?"
    r'(?<post>COP|USD|EUR|pesos|d[oó]lares|euros)\b'
    // 45.900 (solo con miles marcados)
    r'|(?<![\w*•.,/:-])(?<c>\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?)(?![\w/:-])',
    caseSensitive: false,
  );

  /// Justo antes: es un saldo o un cupo, no lo que se pagó.
  static final _balanceBefore = RegExp(
    r'(?:saldo|disponible|cupo|limite|restante)[^$\d]{0,25}$',
  );

  /// Primer importe del mensaje que no sea un saldo. [main] es la moneda de
  /// "$" y de los números sin moneda.
  static Money? amount(String text, Currency main) {
    for (final m in _amount.allMatches(text)) {
      final before = text.substring(m.start < 40 ? 0 : m.start - 40, m.start);
      if (_balanceBefore.hasMatch(CaptureText.fold(before))) continue;
      final money = _money(m, main);
      if (money != null) return money;
    }
    return null;
  }

  /// Interpreta un texto que es un importe (el que capturó una plantilla).
  static Money? parseAmount(String raw, Currency main) {
    final m = _amount.firstMatch(raw);
    if (m != null) return _money(m, main);
    return _positive(ImportValues.amount(raw.replaceAll("'", ''), main));
  }

  static Money? _money(RegExpMatch m, Currency main) {
    final mark = '${m.namedGroup('pre') ?? ''}${m.namedGroup('post') ?? ''}'
        .toLowerCase();
    final currency = mark.contains('us') || mark.startsWith('d')
        ? Currencies.usd
        : mark.startsWith('e') || mark == '€'
        ? Currencies.eur
        : mark.contains('cop') || mark == 'pesos'
        ? Currencies.cop
        : main;
    final digits = m.namedGroup('a') ?? m.namedGroup('b') ?? m.namedGroup('c')!;
    return _positive(ImportValues.amount(digits.replaceAll("'", ''), currency));
  }

  static Money? _positive(Money? money) =>
      money != null && money.isPositive ? money : null;

  // ---------------------------------------------------- últimos 4 dígitos

  static final _last4 = RegExp(
    // *1234 · ••1234 · xx1234 · *0001234 (se toman los 4 últimos)
    r'(?:\*+|[•·●∙xX]{2,}|\.{3,})\s?-?\d{0,12}?(?<a>\d{4})(?!\d)'
    r'|(?:terminad[ao]s?|finalizad[ao]s?|ending)\s+(?:en|in|con)\s+\*?'
    r'(?<b>\d{4})(?!\d)'
    r'|(?:tarjeta|cuenta|cta|producto|t\.?\s?cred|t\.?\s?deb|d[eé]bito|'
    r'cr[eé]dito|visa|mastercard)\.?\s*(?:no\.?|n°|#)?\s*(?<c>\d{4})(?![\d/-])',
    caseSensitive: false,
  );

  /// Justo antes: es la cuenta de otra persona, no la propia.
  static final _otherAccount = RegExp(
    r'\b(?:a|hacia)\s+(?:la\s+|una\s+)?(?:cuenta|cta|llave|producto|nequi|'
    r'daviplata)\b[^,.;\n]{0,25}$',
  );

  /// Los 4 últimos dígitos de la tarjeta o cuenta propia.
  static String? last4(String text) {
    for (final m in _last4.allMatches(text)) {
      // Incluye "cuenta" si la coincidencia empieza por esa palabra.
      final digits =
          m.namedGroup('a') ?? m.namedGroup('b') ?? m.namedGroup('c');
      final before = text.substring(
        m.start < 40 ? 0 : m.start - 40,
        m.end - digits!.length,
      );
      if (_otherAccount.hasMatch(
        CaptureText.fold(before).replaceAll(RegExp(r'[*•·●∙\d]+$'), ''),
      )) {
        continue;
      }
      return digits;
    }
    return null;
  }

  // --------------------------------------------------------- fecha y hora

  static final _date = RegExp(
    r'(?<!\d)(\d{4}[/-]\d{1,2}[/-]\d{1,2}|\d{1,2}[/-]\d{1,2}[/-]\d{2}(?:\d{2})?)'
    r'(?!\d)',
  );
  static final _dateWords = RegExp(
    r'(?<!\d)(\d{1,2})\s?(?:de\s)?-?\s?(ene|feb|mar|abr|may|jun|jul|ago|sep|oct|nov|dic)'
    r'[a-z]*\.?,?\s?(?:de[l]?\s)?-?\s?(\d{4})',
  );
  static const _months = [
    'ene', 'feb', 'mar', 'abr', 'may', 'jun', //
    'jul', 'ago', 'sep', 'oct', 'nov', 'dic',
  ];
  static final _time = RegExp(
    r'(?<![\d:])(\d{1,2}):(\d{2})(?::\d{2})?(?!\d)\s?([ap])?\.?\s?m?',
    caseSensitive: false,
  );

  /// Cuándo ocurrió según el mensaje. Si no lo dice, o dice algo imposible
  /// (futuro, hace meses), es el momento en que llegó.
  static DateTime occurredAt(String text, DateTime receivedAt) {
    final date = _findDate(text);
    if (date == null) return receivedAt;
    final received = LocalDate.fromDateTime(receivedAt);
    if (date.isAfter(received.addDays(1)) ||
        date.isBefore(received.addDays(-60))) {
      return receivedAt;
    }
    final time = _findTime(text);
    if (time == null) {
      return date == received
          ? receivedAt
          : DateTime(date.year, date.month, date.day, 12);
    }
    return DateTime(date.year, date.month, date.day, time.$1, time.$2);
  }

  static LocalDate? _findDate(String text) {
    if (_date.firstMatch(text) case final m?) {
      if (ImportValues.date(m[1]!) case final d?) return d;
    }
    if (_dateWords.firstMatch(CaptureText.fold(text)) case final m?) {
      final month = _months.indexOf(m[2]!) + 1;
      return ImportValues.date('${m[3]}-$month-${m[1]}');
    }
    return null;
  }

  static (int, int)? _findTime(String text) {
    final m = _time.firstMatch(text);
    if (m == null) return null;
    var hour = int.parse(m[1]!);
    final minute = int.parse(m[2]!);
    final half = m[3]?.toLowerCase();
    if (half == 'p' && hour < 12) hour += 12;
    if (half == 'a' && hour == 12) hour = 0;
    return hour > 23 || minute > 59 ? null : (hour, minute);
  }

  // ------------------------------------------------------------ comercio

  /// Dónde termina un comercio dentro de una frase.
  static const merchantEnd =
      r'(?=\s+(?:con|desde|por|usando|mediante|hoy|el\s+\d+|a\s+las|de\s+tu|'
      r'en\s+tu|en\s+su|ref|aut)\b|\s+\d{1,2}[:/]\d{2}|\s*\*\d|\s*\n|[.,;]\s|'
      r'[.,;]?\s*$)';

  static final _in = RegExp(
    r'\ben\s+(?!tu\b|su\b|la\s+cuenta)(.{2,60}?)' + merchantEnd,
    caseSensitive: false,
  );
  static final _to = RegExp(
    r'\ba\s+(?!las\b|tu\b|su\b|la\s+cuenta)(.{2,60}?)' + merchantEnd,
    caseSensitive: false,
  );
  static final _from = RegExp(
    r'\bde\s+(?!tu\b|su\b|\$|\d)(.{2,60}?)' + merchantEnd,
    caseSensitive: false,
  );

  /// "en RAPPI", "a Juan P"; en un ingreso, "de Empresa".
  static String? merchant(String text, {required bool income}) {
    for (final pattern in income ? [_from] : [_in, _to]) {
      for (final m in pattern.allMatches(text)) {
        final name = CaptureText.cleanMerchant(m[1]);
        if (name != null) return name;
      }
    }
    return null;
  }
}

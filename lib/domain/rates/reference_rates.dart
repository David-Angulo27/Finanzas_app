import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../core/money/exchange_rate.dart';

/// Tasas de referencia automáticas (D93): cuánto vale cada moneda frente al
/// dólar, según el banco central de su país cuando lo hay. Se piden a
/// Frankfurter (frankfurter.dev) una vez al día y se guardan en el teléfono.
///
/// Son referencias oficiales publicadas una o pocas veces al día, no
/// cotizaciones al instante: el banco puede aplicar otra, y la tasa se puede
/// corregir a mano en cada movimiento.

/// Una moneda frente al dólar: [perUsdMicros] millonésimas de [code] por
/// cada dólar.
final class ReferenceLeg {
  ReferenceLeg({
    required this.code,
    required this.perUsdMicros,
    required this.date,
    this.provider,
  }) {
    if (!Currencies.isSupported(code) || code == Currencies.usd.code) {
      throw ArgumentError.value(code, 'code', 'Moneda no válida');
    }
    if (perUsdMicros <= 0 || perUsdMicros > ExchangeRate.maxMicros) {
      throw ArgumentError.value(perUsdMicros, 'perUsdMicros', 'Fuera de rango');
    }
  }

  final String code;
  final int perUsdMicros;

  /// Día de la publicación.
  final LocalDate date;

  /// Clave del banco central que la publicó (por ejemplo `BANREP`); `null`
  /// si es el promedio de varios.
  final String? provider;

  @override
  bool operator ==(Object other) =>
      other is ReferenceLeg &&
      other.code == code &&
      other.perUsdMicros == perUsdMicros &&
      other.date == date &&
      other.provider == provider;

  @override
  int get hashCode => Object.hash(code, perUsdMicros, date, provider);
}

/// La tasa de referencia entre dos monedas, con su origen.
final class ReferenceRate {
  const ReferenceRate({
    required this.rate,
    required this.date,
    required this.sources,
  });

  final ExchangeRate rate;

  /// La fecha más antigua de las dos publicaciones usadas.
  final LocalDate date;

  /// Quién la publicó, para mostrarlo ("TRM del Banco de la República").
  final List<String> sources;

  /// "Referencia del 22 dic · TRM del Banco de la República".
  String get sourceText => sources.join(' y ');
}

abstract final class ReferenceRates {
  /// El banco central de cada moneda en Frankfurter. Si lo publica, se usa
  /// su tasa (la TRM, en el caso del peso colombiano); si no, el promedio de
  /// los bancos centrales que la publican.
  static const homeProviders = {
    'COP': 'BANREP',
    'ARS': 'BCRA',
    'BOB': 'BCBO',
    'BRL': 'BCB',
    'CLP': 'BCCH',
    'CRC': 'BCCR',
    'DOP': 'BCRD',
    'HNL': 'BCH',
    'MXN': 'BANXICO',
    'NIO': 'BCN',
    'PEN': 'BCRP',
    'PYG': 'BCP',
    'UYU': 'BCU',
    'VES': 'BCV',
    'CAD': 'BOC',
    'EUR': 'ECB',
    'GBP': 'BOE',
    'SEK': 'RB',
    'NOK': 'NB',
    'DKK': 'DNB',
    'PLN': 'NBP',
    'CZK': 'CNB',
    'HUF': 'MNB',
    'RON': 'BNR',
  };

  /// Nombre que se muestra de cada banco central.
  static const providerNames = {
    'BANREP': 'TRM del Banco de la República',
    'BCRA': 'Banco Central de la República Argentina',
    'BCBO': 'Banco Central de Bolivia',
    'BCB': 'Banco Central do Brasil',
    'BCCH': 'Banco Central de Chile',
    'BCCR': 'Banco Central de Costa Rica',
    'BCRD': 'Banco Central de la República Dominicana',
    'BCH': 'Banco Central de Honduras',
    'BANXICO': 'Banco de México',
    'BCN': 'Banco Central de Nicaragua',
    'BCRP': 'Banco Central de Reserva del Perú',
    'BCP': 'Banco Central del Paraguay',
    'BCU': 'Banco Central del Uruguay',
    'BCV': 'Banco Central de Venezuela',
    'BOC': 'Banco de Canadá',
    'ECB': 'Banco Central Europeo',
    'BOE': 'Banco de Inglaterra',
    'RB': 'Banco de Suecia',
    'NB': 'Banco de Noruega',
    'DNB': 'Banco Nacional de Dinamarca',
    'NBP': 'Banco Nacional de Polonia',
    'CNB': 'Banco Nacional Checo',
    'MNB': 'Banco Nacional de Hungría',
    'BNR': 'Banco Nacional de Rumania',
  };

  /// Lo que se muestra cuando no hay un banco central propio.
  static const blendedName = 'promedio de bancos centrales';

  static String sourceName(String? provider) =>
      providerNames[provider] ?? blendedName;

  /// Todas las monedas que se piden: el catálogo sin el dólar. Es la misma
  /// lista para todos, así que no dice qué monedas usa la persona.
  static List<String> get requested => [
    for (final c in Currencies.all)
      if (c.code != Currencies.usd.code) c.code,
  ];

  static const _scale = 1000000;

  /// La tasa entre [a] y [b] a partir de [legs]; `null` si falta alguna.
  static ReferenceRate? between(
    Map<String, ReferenceLeg> legs,
    String a,
    String b,
  ) {
    if (a == b) return null;
    const usd = 'USD';
    if (a != usd && !legs.containsKey(a)) return null;
    if (b != usd && !legs.containsKey(b)) return null;
    final (:base, :quote) = ExchangeRate.pairOf(a, b);
    // Millonésimas de cada moneda por dólar; el dólar, 1.
    BigInt perUsd(String code) =>
        BigInt.from(code == usd ? _scale : legs[code]!.perUsdMicros);
    // 1 base = (quote por dólar) / (base por dólar) quote.
    final q = perUsd(quote);
    final bs = perUsd(base);
    final micros = rounded(
      ((q * BigInt.from(_scale) + bs ~/ BigInt.two) ~/ bs).toInt(),
    );
    if (micros <= 0 || micros > ExchangeRate.maxMicros) return null;
    final used = [
      for (final code in [base, quote])
        if (code != usd) legs[code]!,
    ];
    final date = used
        .map((l) => l.date)
        .reduce((x, y) => x.isBefore(y) ? x : y);
    final sources = <String>[];
    for (final l in used) {
      final name = sourceName(l.provider);
      if (!sources.contains(name)) sources.add(name);
    }
    return ReferenceRate(
      rate: ExchangeRate.of(base, quote, micros),
      date: date,
      sources: sources,
    );
  }

  /// Con los decimales con que se publican: 2 desde 1.000 (la TRM, 3.405,82),
  /// 4 desde 1 (1 EUR = 1,0839 USD) y 6 por debajo. Al cruzar dos tasas
  /// salen más decimales de los que tiene sentido proponer.
  static int rounded(int micros) {
    final step = micros >= 1000 * _scale
        ? 10000
        : micros >= _scale
        ? 100
        : 1;
    final value = (micros + step ~/ 2) ~/ step * step;
    return value > 0 ? value : micros;
  }

  /// ¿Hay que pedirlas otra vez? Una vez al día, y no antes de 6 horas de un
  /// intento, para no insistir sin internet.
  static bool shouldRefresh({
    required DateTime now,
    DateTime? lastAttempt,
    DateTime? lastSuccess,
  }) {
    if (lastAttempt != null &&
        now.difference(lastAttempt) < const Duration(hours: 6)) {
      return false;
    }
    if (lastSuccess == null) return true;
    return LocalDate.fromDateTime(lastSuccess) != LocalDate.fromDateTime(now);
  }
}

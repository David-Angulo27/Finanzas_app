import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/local_date.dart';
import '../../core/money/exchange_rate.dart';
import '../../domain/rates/reference_rates.dart';

/// De dónde salen las tasas de referencia (D93). Las pruebas lo sustituyen.
abstract interface class ReferenceRatesSource {
  /// Las tasas de hoy de todo el catálogo frente al dólar. Falla si no hay
  /// red o si la respuesta no se entiende.
  Future<List<ReferenceLeg>> fetch();
}

/// Frankfurter (frankfurter.dev): gratis, sin clave, permite uso comercial y
/// guardar las tasas. Publica la tasa de cada banco central.
///
/// La petición es la misma para todos: el catálogo completo, sin montos,
/// cuentas ni nada de la persona o del teléfono. Solo https a un servidor
/// fijo, sin redirecciones y con tamaño y tiempo máximos.
final class FrankfurterSource implements ReferenceRatesSource {
  const FrankfurterSource();

  static const host = 'api.frankfurter.dev';
  static const _maxBytes = 512 * 1024;
  static const _timeout = Duration(seconds: 15);

  static Uri get uri => Uri.https(host, '/v2/rates', {
    'base': 'USD',
    'quotes': ReferenceRates.requested.join(','),
    'expand': 'providers',
  });

  @override
  Future<List<ReferenceLeg>> fetch() async {
    final client = HttpClient()
      ..userAgent = null
      ..connectionTimeout = _timeout;
    try {
      return FrankfurterParser.parse(await _read(client).timeout(_timeout));
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _read(HttpClient client) async {
    final request = await client.getUrl(uri);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Respuesta ${response.statusCode}');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      bytes.add(part);
      if (bytes.length > _maxBytes) {
        throw const HttpException('La respuesta es demasiado grande');
      }
    }
    return utf8.decode(bytes.takeBytes());
  }
}

/// Lee la respuesta de `/v2/rates?base=USD&expand=providers`. Todo lo que no
/// es del catálogo, no tiene sentido o viene de otra base se descarta; si no
/// queda nada, falla.
abstract final class FrankfurterParser {
  static List<ReferenceLeg> parse(String body) {
    final Object? data;
    try {
      data = jsonDecode(body);
    } on FormatException {
      throw const FormatException('Respuesta de tasas no válida');
    }
    if (data is! List) {
      throw const FormatException('Respuesta de tasas no válida');
    }
    final wanted = ReferenceRates.requested.toSet();
    final legs = <String, ReferenceLeg>{};
    for (final row in data) {
      final leg = _leg(row, wanted);
      if (leg != null) legs[leg.code] = leg;
    }
    if (legs.isEmpty) throw const FormatException('Sin tasas');
    return legs.values.toList();
  }

  static ReferenceLeg? _leg(Object? row, Set<String> wanted) {
    if (row is! Map) return null;
    final quote = row['quote'];
    if (row['base'] != 'USD' || quote is! String || !wanted.contains(quote)) {
      return null;
    }
    // Primero el banco central del país; si no, el promedio.
    final home = ReferenceRates.homeProviders[quote];
    final providers = row['providers'];
    if (home != null && providers is List) {
      for (final p in providers) {
        if (p is! Map || p['key'] != home) continue;
        final leg = _build(quote, p['rate'], p['date'], home);
        if (leg != null) return leg;
      }
    }
    return _build(quote, row['rate'], row['date'], null);
  }

  static ReferenceLeg? _build(
    String code,
    Object? rate,
    Object? date,
    String? provider,
  ) {
    final micros = rate is num ? toMicros(rate) : null;
    final day = date is String ? _date(date) : null;
    if (micros == null || day == null) return null;
    try {
      return ReferenceLeg(
        code: code,
        perUsdMicros: micros,
        date: day,
        provider: provider,
      );
    } on ArgumentError {
      return null;
    }
  }

  static LocalDate? _date(String text) {
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(text)) return null;
    try {
      return LocalDate.parse(text);
    } on Object {
      return null;
    }
  }

  /// El número tal como venía escrito ("3436.03"), en millonésimas y
  /// redondeado; sin pasar por cuentas con decimales.
  static int? toMicros(num value) {
    final text = value.toString();
    final match = RegExp(r'^(\d+)(?:\.(\d+))?$').firstMatch(text);
    if (match == null) return null;
    final whole = BigInt.parse(match[1]!);
    final fraction = match[2] ?? '';
    final kept = fraction.length > 6 ? fraction.substring(0, 6) : fraction;
    var micros =
        whole * BigInt.from(1000000) + BigInt.parse(kept.padRight(6, '0'));
    if (fraction.length > 6 && fraction.codeUnitAt(6) >= 0x35) {
      micros += BigInt.one;
    }
    if (micros <= BigInt.zero || micros > BigInt.from(ExchangeRate.maxMicros)) {
      return null;
    }
    return micros.toInt();
  }
}

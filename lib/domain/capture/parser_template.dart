import 'dart:convert';

import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import 'capture.dart';
import 'capture_text.dart';
import 'field_finders.dart';

/// De dónde salió una plantilla. En el orden en que se prueban.
enum TemplateOrigin {
  /// La enseñó el usuario.
  learned,

  /// Se descargó.
  remote,

  /// Viene con la app.
  base,
}

/// Lo que una plantilla leyó de un mensaje.
typedef TemplateMatch = ({
  Money? amount,
  String? merchant,
  String? last4,
  String? date,
});

/// Formato de mensaje de un banco o emisor (capa 1).
///
/// El patrón es una expresión regular con grupos nombrados (`amount`,
/// `merchant`, `last4`, `date`). Para no repetirlos, acepta `{amount}`,
/// `{merchant}`, `{last4}` y `{end}` (dónde termina un comercio).
final class ParserTemplate {
  ParserTemplate._({
    required this.id,
    required this.issuer,
    required this.type,
    required this.pattern,
    required this.version,
    required this.origin,
    required this.sources,
    required this.match,
    required this._regex,
  });

  /// Lee y valida una plantilla. Lanza [FormatException] si no sirve: las
  /// descargadas y las aprendidas no son de confianza.
  factory ParserTemplate.fromJson(
    Map<String, Object?> json, {
    required TemplateOrigin origin,
  }) {
    T read<T>(String key) => switch (json[key]) {
      final T value => value,
      _ => throw FormatException('Plantilla sin "$key"'),
    };
    List<String> list(String key) => switch (json[key]) {
      null => const [],
      final List<Object?> values when values.every((v) => v is String) => [
        ...values.cast<String>(),
      ],
      _ => throw FormatException('"$key" debe ser una lista'),
    };
    final pattern = read<String>('pattern');
    return ParserTemplate._(
      id: read<String>('id'),
      issuer: read<String>('issuer'),
      type:
          DetectedType.values.asNameMap()[read<String>('type')] ??
          (throw const FormatException('Tipo desconocido')),
      pattern: pattern,
      version: read<int>('version'),
      origin: origin,
      sources: {
        for (final s in list('sources'))
          CaptureSource.values.asNameMap()[s] ??
              (throw const FormatException('Fuente desconocida')),
      },
      match: [for (final m in list('match')) CaptureText.fold(m)],
      regex: _compile(pattern),
    );
  }

  static const maxPattern = 600;

  /// Repeticiones dentro de repeticiones, como `(a+)+`: con un mensaje
  /// hecho a propósito pueden trabar el teléfono.
  static final _nested = RegExp(r'\([^()]*[+*][^()]*\)(?:[+*]|\{\d+,\})');

  static const _macros = {
    '{amount}':
        r"(?<amount>(?:US\$|USD\s?\$?|COP\s?\$?|EUR|€|\$)?\s?\d(?:[\d.,']*\d)?"
        r'(?:\s?(?:COP|USD|EUR)\b)?)',
    '{merchant}': r'(?<merchant>[^\n]{2,60}?)',
    '{last4}': r'(?:\*+|[•·●∙xX]{1,}|\.{3,})?\s?\d{0,12}?(?<last4>\d{4})(?!\d)',
    '{end}': FieldFinders.merchantEnd,
  };

  static RegExp _compile(String pattern) {
    if (pattern.isEmpty || pattern.length > maxPattern) {
      throw const FormatException('Patrón vacío o demasiado largo');
    }
    if (_nested.hasMatch(pattern)) {
      throw const FormatException('Patrón con repeticiones anidadas');
    }
    var source = pattern;
    for (final MapEntry(:key, :value) in _macros.entries) {
      source = source.replaceFirst(key, value);
    }
    if (!source.contains('(?<amount>')) {
      throw const FormatException('El patrón no dice dónde está el importe');
    }
    return RegExp(source, caseSensitive: false);
  }

  final String id;
  final String issuer;
  final DetectedType type;
  final String pattern;
  final int version;
  final TemplateOrigin origin;

  /// Vacío = cualquiera.
  final Set<CaptureSource> sources;

  /// Alguno debe aparecer en el remitente o en el texto. Vacío = cualquiera.
  final List<String> match;
  final RegExp _regex;

  Map<String, Object?> toJson() => {
    'id': id,
    'issuer': issuer,
    'type': type.name,
    'version': version,
    'pattern': pattern,
    if (sources.isNotEmpty) 'sources': [for (final s in sources) s.name],
    if (match.isNotEmpty) 'match': match,
  };

  bool _isFor(CaptureSource source) => switch (source) {
    _ when sources.isEmpty || sources.contains(source) => true,
    // Lo pegado a mano pudo venir de cualquier fuente.
    CaptureSource.manual => true,
    // La app de un banco escribe como sus SMS.
    CaptureSource.bankApp => sources.contains(CaptureSource.sms),
    _ => false,
  };

  /// Lo que leyó de [text], o `null` si no es de este formato.
  TemplateMatch? read(RawCapture raw, String text, Currency main) {
    if (!_isFor(raw.source)) return null;
    if (match.isNotEmpty) {
      final where = CaptureText.fold('${raw.sender ?? ''} $text');
      if (!match.any(where.contains)) return null;
    }
    final found = _regex.firstMatch(text);
    if (found == null) return null;
    String? group(String name) =>
        found.groupNames.contains(name) ? found.namedGroup(name) : null;
    final amount = group('amount');
    return (
      amount: amount == null ? null : FieldFinders.parseAmount(amount, main),
      merchant: CaptureText.cleanMerchant(group('merchant')),
      last4: group('last4'),
      date: group('date'),
    );
  }
}

/// Plantillas en el orden en que se prueban.
abstract final class TemplateSet {
  static const maxTemplates = 300;

  /// Lee un archivo de plantillas. Si una sola está mal, se rechaza todo:
  /// mejor seguir con la copia que ya servía.
  static List<ParserTemplate> parse(
    String json, {
    required TemplateOrigin origin,
  }) {
    final Object? data = jsonDecode(json);
    if (data is! Map<String, Object?>) {
      throw const FormatException('El archivo de plantillas no es válido');
    }
    final list = data['templates'];
    if (list is! List<Object?> || list.length > maxTemplates) {
      throw const FormatException('El archivo de plantillas no es válido');
    }
    final ids = <String>{};
    return [
      for (final item in list)
        if (item is Map<String, Object?>)
          () {
            final t = ParserTemplate.fromJson(item, origin: origin);
            if (!ids.add(t.id)) throw FormatException('Repetida: ${t.id}');
            return t;
          }()
        else
          throw const FormatException('Plantilla inválida'),
    ];
  }

  /// Junta las de varios orígenes: primero las enseñadas. De una misma
  /// plantilla queda la versión más nueva.
  static List<ParserTemplate> merge(Iterable<ParserTemplate> all) {
    final best = <String, ParserTemplate>{};
    for (final t in all) {
      final other = best[t.id];
      if (other == null || t.version > other.version) best[t.id] = t;
    }
    return [
      for (final origin in TemplateOrigin.values)
        for (final t in best.values)
          if (t.origin == origin) t,
    ];
  }
}

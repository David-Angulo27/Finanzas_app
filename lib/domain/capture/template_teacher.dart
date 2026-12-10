import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import '../errors.dart';
import 'capture.dart';
import 'capture_text.dart';
import 'field_finders.dart';
import 'parser_template.dart';

/// Lo que el usuario puede señalar en un mensaje.
enum TaughtField {
  amount('Valor'),
  merchant('Comercio'),
  last4('4 dígitos');

  const TaughtField(this.label);

  final String label;
}

/// Pedazo de un mensaje, entre dos posiciones.
typedef TextPick = ({int start, int end});

/// Formato aprendido y lo que lee en el mensaje con el que se enseñó.
typedef TaughtFormat = ({
  ParserTemplate template,
  Money? amount,
  String? merchant,
  String? last4,
});

/// "Enséñale a la app" (capa 4): con lo que el usuario señaló en un mensaje
/// arma una plantilla para ese emisor. Desde ahí, esos mensajes los lee la
/// capa 1.
///
/// La plantilla no guarda el mensaje: solo las palabras que rodean cada dato,
/// que es lo que se repite en el siguiente.
abstract final class TemplateTeacher {
  /// Palabras que se recuerdan antes del primer dato y entre uno y otro.
  static const _before = 3;
  static const _between = 6;
  static const _after = 2;

  static final _word = RegExp(r'[^\s·]+');

  /// Palabras del mensaje, para tocarlas.
  static List<TextPick> words(String text) => [
    for (final m in _word.allMatches(text)) (start: m.start, end: m.end),
  ];

  /// Lanza [DomainException] si con lo señalado no se puede reconocer el
  /// siguiente mensaje. [text] puede venir con partes tapadas (`•`).
  static TaughtFormat teach({
    required String id,
    required String text,
    required String issuer,
    required DetectedType type,
    required Map<TaughtField, TextPick> picks,
    Set<CaptureSource> sources = const {},
    Currency main = Currencies.cop,
  }) {
    final name = issuer.trim();
    if (name.isEmpty) {
      throw const DomainException('Escribe de qué banco o app es el mensaje.');
    }
    if (!picks.containsKey(TaughtField.amount)) {
      throw const DomainException('Toca en el mensaje el valor.');
    }
    final found = {
      for (final MapEntry(key: field, value: pick) in picks.entries)
        field: _narrow(field, text, pick),
    };
    final order = found.entries.toList()
      ..sort((a, b) => a.value.start.compareTo(b.value.start));

    final pattern = StringBuffer();
    final literals = StringBuffer();
    void add(String words) {
      literals.write(words);
      pattern.write(_literal(words));
    }

    var at = 0;
    for (final (i, MapEntry(key: field, value: pick)) in order.indexed) {
      if (pick.start < at) {
        throw const DomainException('Cada palabra puede ser un solo dato.');
      }
      final gap = text.substring(at, pick.start);
      if (i > 0 && _word.allMatches(gap).length > _between) {
        add(_first(gap, _between ~/ 2));
        pattern.write(r'[\s\S]{0,200}?');
        add(_last(gap, _between ~/ 2));
      } else if (i == 0 && gap.trim().isEmpty) {
        pattern.write('^');
      } else {
        add(i == 0 ? _last(gap, _before) : gap);
      }
      final symbol = field == TaughtField.amount
          ? _symbol.firstMatch(text.substring(pick.start, pick.end))?.group(0)
          : null;
      // Con su signo: así "TIENDA 24 $18.500" no confunde el 24 con el valor.
      if (symbol != null) pattern.write('(?=${RegExp.escape(symbol)})');
      pattern.write('{${field.name}}');
      at = pick.end;
    }
    var rest = text.substring(at);
    if (text.length >= CaptureText.maxSnippet) {
      // Pudo quedar cortado a mitad de una palabra.
      rest = rest.replaceFirst(RegExp(r'[^\s·]+$'), '');
    }
    final endsInMerchant = order.last.key == TaughtField.merchant;
    if (endsInMerchant && rest.trim().isEmpty) {
      pattern.write('{end}');
    } else if (endsInMerchant || _letters(literals) < _minLetters) {
      add(_first(rest, _after));
    }
    if (_letters(literals) < _minLetters) {
      throw const DomainException(
        'Este mensaje tiene muy pocas palabras para reconocer el siguiente.',
      );
    }

    final ParserTemplate template;
    final folded = CaptureText.fold(name);
    try {
      template = ParserTemplate.fromJson({
        'id': id,
        'issuer': name.length > 60 ? name.substring(0, 60) : name,
        'type': type.name,
        'version': 1,
        'pattern': pattern.toString(),
        if (sources.isNotEmpty) 'sources': [for (final s in sources) s.name],
        // Si el mensaje dice de quién es, el siguiente también lo dirá.
        if (folded.length >= 3 && CaptureText.fold(text).contains(folded))
          'match': [folded],
      }, origin: TemplateOrigin.learned);
    } on FormatException {
      throw const DomainException(
        'No pudimos aprender este formato. Prueba señalando menos palabras.',
      );
    }

    // Antes de guardarla: tiene que leer aquí justo lo que se señaló.
    final visible = text.replaceAll('•', '1');
    String? shown(TaughtField f) => switch (found[f]) {
      null => null,
      final p => visible.substring(p.start, p.end),
    };
    final read = template.read(
      RawCapture(
        source: CaptureSource.manual,
        text: visible,
        receivedAt: DateTime(2000),
        sender: name,
      ),
      visible,
      main,
    );
    final amount = FieldFinders.parseAmount(shown(TaughtField.amount)!, main);
    final merchant = CaptureText.cleanMerchant(shown(TaughtField.merchant));
    final last4 = shown(TaughtField.last4);
    if (amount == null ||
        read == null ||
        read.amount != amount ||
        read.merchant != merchant ||
        read.last4 != last4) {
      throw const DomainException(
        'No pudimos aprender este formato. Revisa las palabras que tocaste.',
      );
    }
    T? ifVisible<T>(TaughtField f, T? value) => switch (found[f]) {
      null => null,
      final p => text.substring(p.start, p.end).contains('•') ? null : value,
    };
    return (
      template: template,
      amount: ifVisible(TaughtField.amount, amount),
      merchant: ifVisible(TaughtField.merchant, merchant),
      last4: ifVisible(TaughtField.last4, last4),
    );
  }

  static const _minLetters = 4;

  static int _letters(StringBuffer text) =>
      RegExp('[a-z]').allMatches(CaptureText.fold('$text')).length;

  static final _symbol = RegExp(
    r'^(?:US\$|USD|COP|EUR|€|\$)',
    caseSensitive: false,
  );
  static final _amount = RegExp(
    r'(?:(?:US\$|USD\s?\$?|COP\s?\$?|EUR|€|\$)\s?)?'
    r"[\d•](?:[\d•.,']*[\d•])?(?:\s?(?:COP|USD|EUR)\b)?",
    caseSensitive: false,
  );
  static final _digits = RegExp(r'[\d•]{4}(?![\d•])');
  static final _edges = RegExp(r'^[\s.,;:\-"]+|[\s.,;:\-"]+$');

  /// Justo el dato, dentro de las palabras que se tocaron: sin la coma ni el
  /// asterisco que traían pegados.
  static TextPick _narrow(TaughtField field, String text, TextPick pick) {
    final picked = text.substring(pick.start, pick.end);
    TextPick part(int start, int end) =>
        (start: pick.start + start, end: pick.start + end);
    switch (field) {
      case TaughtField.amount:
        final m = _amount.firstMatch(picked);
        if (m == null) {
          throw const DomainException('El valor tiene que ser un número.');
        }
        return part(m.start, m.end);
      case TaughtField.last4:
        final m = _digits.firstMatch(picked);
        if (m == null) {
          throw const DomainException(
            'Los 4 dígitos tienen que ser 4 números seguidos.',
          );
        }
        return part(m.start, m.end);
      case TaughtField.merchant:
        final name = picked.replaceAll(_edges, '');
        if (CaptureText.cleanMerchant(name) == null) {
          throw const DomainException('Eso no parece un comercio.');
        }
        final start = picked.indexOf(name);
        return part(start, start + name.length);
    }
  }

  /// Las primeras [n] palabras de [text], con lo que haya antes de ellas.
  static String _first(String text, int n) {
    final all = _word.allMatches(text).toList();
    return all.length <= n ? text : text.substring(0, all[n - 1].end);
  }

  /// Las últimas [n] palabras, con lo que haya después de ellas.
  static String _last(String text, int n) {
    final all = _word.allMatches(text).toList();
    return all.length <= n ? text : text.substring(all[all.length - n].start);
  }

  static final _pieces = RegExp(
    r'(?<link>(?:https?://|www\.)\S+|\S+@\S+\.\S+|(?<![\d•])•••(?![\d•]))'
    r"|(?<number>[\d•][\d•.,']*)|(?<space>[\s·]+)|(?<other>.)",
    caseSensitive: false,
  );

  /// Palabras que se esperan igual en el siguiente mensaje. Los números sí
  /// cambian: solo se espera que haya uno.
  static String _literal(String text) => _pieces.allMatches(text).map((m) {
    if (m.namedGroup('link') != null) return r'\S+';
    if (m.namedGroup('number') != null) return r"[\d•][\d•.,']*";
    if (m.namedGroup('space') != null) return r'[\s·]+';
    final other = m.namedGroup('other')!;
    // Un paréntesis confundiría a la revisión de repeticiones anidadas.
    return '()'.contains(other) ? '.' : RegExp.escape(other);
  }).join();
}

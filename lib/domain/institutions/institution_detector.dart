import 'country.dart';
import 'institution.dart';

enum DetectionConfidence {
  /// Se reconoce con certeza: se aplica sola.
  high,

  /// Parece, pero hay que preguntar.
  medium,
}

final class Detection {
  const Detection({this.institution, this.network, this.confidence});

  final Institution? institution;
  final CardNetwork? network;

  /// `null` si no se reconoció ninguna entidad.
  final DetectionConfidence? confidence;

  /// La entidad, solo si es segura.
  Institution? get sure =>
      confidence == DetectionConfidence.high ? institution : null;
}

/// Reconoce la entidad y la franquicia en el nombre que escribió el usuario
/// (D63). Sin conexión y solo en los formularios y la migración: las listas
/// leen lo ya guardado. Busca entre las de [country] y las internacionales
/// (D96): "Banco Popular" es uno en Colombia y otro en República Dominicana.
Detection detectInstitution(String text, {String country = Countries.home}) {
  final aliases = _aliasesOf(country);
  final full = normalizeName(text);
  if (full.isEmpty) return const Detection();
  final core = _withoutGeneric(full);
  final network = _network(full);
  Detection found(Institution i, DetectionConfidence c) =>
      Detection(institution: i, network: network, confidence: c);

  // 1. El nombre es justo un alias.
  for (final a in aliases) {
    if (a.text == full || a.text == core) {
      return found(a.institution, DetectionConfidence.high);
    }
  }

  // 2. Un alias aparece como palabra completa; gana el más largo (van
  // ordenados así): "davi plata" antes que "davi".
  for (final a in aliases) {
    if (_hasWord(full, a.text)) {
      return found(
        a.institution,
        a.common ? DetectionConfidence.medium : DetectionConfidence.high,
      );
    }
  }

  // 3. Errores de escritura, solo desde 5 letras: con menos, "David"
  // parecería "davi".
  final words = core.split(' ');
  for (final a in aliases) {
    if (a.common || a.text.length < 5 || a.text.contains(' ')) continue;
    final limit = a.text.length >= 7 ? 2 : 1;
    if (words.any((w) => _distance(w, a.text, limit) <= limit)) {
      return found(a.institution, DetectionConfidence.medium);
    }
  }
  return Detection(network: network);
}

/// Minúsculas, sin tildes ni signos y con espacios simples.
String normalizeName(String text) {
  final out = StringBuffer();
  for (final rune in text.toLowerCase().runes) {
    final c = String.fromCharCode(rune);
    final plain = _accents[c] ?? c;
    out.write(_word.hasMatch(plain) ? plain : ' ');
  }
  return out.toString().trim().replaceAll(_spaces, ' ');
}

/// Dos letras en mayúscula para el avatar, o `null` si el nombre no tiene
/// letras ni números: las iniciales de las dos primeras palabras que
/// distinguen a la cuenta, o las dos primeras letras si solo hay una.
String? initialsOf(String name) {
  final full = normalizeName(name);
  final core = _withoutGeneric(full);
  final words = (core.isEmpty ? full : core).split(' ');
  if (words.first.isEmpty) return null;
  final letters = words.length > 1 ? words[0][0] + words[1][0] : words.first;
  return letters.substring(0, letters.length < 2 ? 1 : 2).toUpperCase();
}

final _word = RegExp('[a-z0-9]');
final _spaces = RegExp(r'\s+');

const _accents = {
  'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', //
  'à': 'a', 'è': 'e', 'ì': 'i', 'ò': 'o', 'ù': 'u', 'ç': 'c',
};

/// Palabras que no identifican a ninguna entidad.
const _generic = {
  'banco', 'bank', 'cuenta', 'tarjeta', 'ahorros', 'ahorro', 'credito', //
  'debito', 'corriente', 'joven', 'jovenes', 'clasica', 'gold', 'platinum',
  'black', 'billetera', 'mi', 'de', 'la', 'el',
};

String _withoutGeneric(String normalized) =>
    normalized.split(' ').where((w) => !_generic.contains(w)).join(' ');

bool _hasWord(String text, String word) => ' $text '.contains(' $word ');

CardNetwork? _network(String normalized) {
  for (final n in CardNetwork.values) {
    if (n.aliases.any((a) => _hasWord(normalized, a))) return n;
  }
  return null;
}

typedef _Alias = ({String text, Institution institution, bool common});

/// Alias normalizados de cada país, del más largo al más corto. Se calculan
/// la primera vez que se usan y quedan en memoria.
final _aliasesByCountry = <String, List<_Alias>>{};

List<_Alias> _aliasesOf(String country) => _aliasesByCountry[country] ??= [
  for (final i in Institutions.forCountry(country)) ...[
    for (final a in {normalizeName(i.name), ...i.aliases})
      if (!i.commonAliases.contains(a))
        (text: a, institution: i, common: false),
    for (final a in i.commonAliases) (text: a, institution: i, common: true),
  ],
]..sort((a, b) => b.text.length.compareTo(a.text.length));

/// Distancia de edición (Levenshtein). Si ya se sabe que pasa de [limit],
/// devuelve `limit + 1` sin terminar.
int _distance(String a, String b, int limit) {
  if ((a.length - b.length).abs() > limit) return limit + 1;
  var previous = List.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final row = [i];
    for (var j = 1; j <= b.length; j++) {
      final change = previous[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1);
      final gap = 1 + (previous[j] < row[j - 1] ? previous[j] : row[j - 1]);
      row.add(change < gap ? change : gap);
    }
    previous = row;
  }
  return previous.last;
}

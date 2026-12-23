import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import 'capture.dart';
import 'capture_text.dart';
import 'field_finders.dart';

/// Palabra que indica si un mensaje es un gasto o un ingreso. El usuario
/// puede agregar las suyas o apagar las de la app.
final class CaptureKeyword {
  const CaptureKeyword(this.word, this.type, {this.isActive = true});

  final String word;
  final DetectedType type;
  final bool isActive;

  static const defaults = [
    CaptureKeyword('compraste', DetectedType.expense),
    CaptureKeyword('compra', DetectedType.expense),
    CaptureKeyword('pagaste', DetectedType.expense),
    CaptureKeyword('pago', DetectedType.expense),
    CaptureKeyword('transferiste', DetectedType.expense),
    CaptureKeyword('transferencia', DetectedType.expense),
    CaptureKeyword('enviaste', DetectedType.expense),
    CaptureKeyword('debito', DetectedType.expense),
    CaptureKeyword('cargo', DetectedType.expense),
    CaptureKeyword('retiro', DetectedType.withdrawal),
    CaptureKeyword('retiraste', DetectedType.withdrawal),
    CaptureKeyword('sacaste', DetectedType.withdrawal),
    CaptureKeyword('avance', DetectedType.withdrawal),
    CaptureKeyword('recibiste', DetectedType.income),
    CaptureKeyword('abono', DetectedType.income),
    CaptureKeyword('consignacion', DetectedType.income),
    CaptureKeyword('consignaron', DetectedType.income),
    CaptureKeyword('te transfirieron', DetectedType.income),
    CaptureKeyword('te transfirio', DetectedType.income),
    CaptureKeyword('te envio', DetectedType.income),
    CaptureKeyword('te enviaron', DetectedType.income),
    CaptureKeyword('te consignaron', DetectedType.income),
    CaptureKeyword('transferencia recibida', DetectedType.income),
    CaptureKeyword('pago recibido', DetectedType.income),
    CaptureKeyword('abonaron', DetectedType.income),
  ];

  /// Palabras que solo nombran algo y no dicen qué pasó: "Transferencia
  /// recibida", "Pago recibido de…" o un retiro con "pago" antes en la
  /// pantalla. Las demás (un verbo o una frase completa) mandan sobre ellas
  /// aunque vayan después.
  static const generic = {
    'compra',
    'pago',
    'transferencia',
    'debito',
    'cargo',
    'abono',
  };

  static final _letters = RegExp(r'^[a-z][a-z ]*[a-z]$');

  /// Cómo se guarda: en minúsculas y sin tildes. `null` si no sirve.
  static String? clean(String word) {
    final w = CaptureText.fold(word.trim()).replaceAll(RegExp(r'\s+'), ' ');
    return w.length < 3 || w.length > 40 || !_letters.hasMatch(w) ? null : w;
  }

  /// Las de la app más las del usuario; las suyas mandan.
  static List<CaptureKeyword> merge(Iterable<CaptureKeyword> own) {
    final all = {
      for (final k in defaults) k.word: k,
      for (final k in own) CaptureText.fold(k.word.trim()): k,
    };
    return [
      for (final MapEntry(:key, :value) in all.entries)
        if (value.isActive && key.isNotEmpty) CaptureKeyword(key, value.type),
    ];
  }
}

typedef GenericMatch = ({
  DetectedType type,
  Money? amount,
  String? merchant,
  String? last4,
});

/// Lector de respaldo (capa 2): palabras clave y reglas generales.
abstract final class GenericExtractor {
  /// Publicidad: habla de dinero, pero nadie pagó nada.
  static final _promo = RegExp(
    r'\b(?:descuentos?|promocion\w*|promo|ofertas?|aprovecha\w*|sorteo|'
    r'ganate|gana|cupon\w*|preaprobad[oa]s?|pre-aprobad[oa]s?|solicita|'
    r'te prestamos|credito facil)\b',
  );

  static final _cardDebt = RegExp(
    r'\b(?:pago|abono)\b.{0,40}\b(?:a|de)\s+(?:tu|su|la)\s+'
    r'(?:tarjeta|tc)\b(?!\s+debito)',
  );

  static GenericMatch? read(
    RawCapture raw,
    String text,
    Currency main,
    List<CaptureKeyword> keywords,
  ) {
    final folded = CaptureText.fold(text);
    final keyword = _keyword(folded, keywords);
    final amount = FieldFinders.amount(text, main);
    final manual = raw.source == CaptureSource.manual;

    if (!manual) {
      if (keyword == null || _promo.hasMatch(folded)) return null;
      // Sin importe solo interesa si de verdad parece un movimiento.
      if (amount == null && !text.contains(RegExp(r'\d'))) return null;
    } else if (amount == null && keyword == null) {
      return null;
    }

    final type = _cardDebt.hasMatch(folded)
        ? DetectedType.cardPayment
        : keyword ?? DetectedType.expense;
    return (
      type: type,
      amount: amount,
      merchant: type == DetectedType.cardPayment
          ? null
          : FieldFinders.merchant(text, income: type == DetectedType.income),
      last4: FieldFinders.last4(text),
    );
  }

  /// La primera palabra clave que aparece; a igual sitio, la más larga.
  /// El tipo que dice el mensaje: la primera palabra que dice qué pasó; si
  /// solo hay palabras que nombran algo ([CaptureKeyword.generic]), la primera
  /// de ellas. A la misma altura, la más larga ("transferencia recibida" y no
  /// "transferencia").
  static DetectedType? _keyword(String folded, List<CaptureKeyword> keywords) {
    DetectedType? best;
    var bestGeneric = true;
    var at = folded.length;
    var length = 0;
    for (final k in keywords) {
      final m = RegExp('\\b${RegExp.escape(k.word)}\\b').firstMatch(folded);
      if (m == null) continue;
      final generic = CaptureKeyword.generic.contains(k.word);
      final better = best == null
          ? true
          : generic != bestGeneric
          ? !generic
          : m.start < at || (m.start == at && k.word.length > length);
      if (better) {
        best = k.type;
        bestGeneric = generic;
        at = m.start;
        length = k.word.length;
      }
    }
    return best;
  }
}

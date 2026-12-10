/// Limpieza, seguridad y privacidad del texto de un mensaje (capa 0).
abstract final class CaptureText {
  /// Un SMS de banco no pasa de 300; lo demás no interesa.
  static const maxLength = 1000;
  static const maxSnippet = 160;

  static final _invisible = RegExp('[̀-ͯ​-‏⁠﻿]');
  static final _blank = RegExp('[ \t   ]+');
  static final _lines = RegExp(r'\s*\n\s*');

  /// Sin caracteres invisibles ni espacios repetidos.
  static String clean(String raw) {
    final cut = raw.length > maxLength ? raw.substring(0, maxLength) : raw;
    return cut
        .replaceAll(_invisible, '')
        .replaceAll(_blank, ' ')
        .replaceAll(_lines, '\n')
        .trim();
  }

  /// Minúsculas y sin tildes.
  static String fold(String text) {
    final out = StringBuffer();
    for (final rune in text.toLowerCase().runes) {
      final c = String.fromCharCode(rune);
      out.write(_accents[c] ?? c);
    }
    return out.toString();
  }

  static const _accents = {
    'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n', //
    'à': 'a', 'è': 'e', 'ì': 'i', 'ò': 'o', 'ù': 'u', 'ç': 'c',
  };

  static final _sensitive = RegExp(
    r'\b(?:codigos?|claves?|otp|contrasenas?|verificacion|verifica|password|'
    r'passcode|verification|one.time|'
    r'no\s+(?:\w+\s+){0,2}comparta\w*|'
    r'rechazad[oa]s?|declinad[oa]s?|declined|negad[oa]s?|'
    r'intentos?\s+fallidos?|fallid[oa]s?|'
    r'no\s+(?:fue\s+|es\s+)?(?:exitos[oa]|aprobad[oa]|autorizad[oa])|'
    r'(?:fondos|saldo|cupo)\s+insuficientes?)\b',
  );

  /// Códigos, claves y pagos rechazados: se descartan sin guardar nada.
  static bool isSensitive(String cleaned) => _sensitive.hasMatch(fold(cleaned));

  static final _link = RegExp(r'(?:https?://|www\.)\S+|\S+@\S+\.\S+');
  static final _balance = RegExp(
    r'((?:saldo|disponible|cupo|l[ií]mite)[^$\d\n]{0,25}\$?\s?)(\d[\d.,]*)',
    caseSensitive: false,
  );

  /// Números que sí se pueden ver: importes con su signo o su moneda,
  /// fechas y horas. El resto de 5 cifras o más (cuentas, teléfonos) se tapa.
  static final _number = RegExp(
    r'(?:US\$|USD|COP|EUR|€|\$)\s?\d[\d.,]*'
    r'|\d[\d.,]*\s?(?:COP|USD|EUR)\b'
    r'|\d{1,4}[/-]\d{1,2}[/-]\d{2,4}'
    r'|\d{1,2}:\d{2}(?::\d{2})?'
    r'|\d(?:[ .-]?\d){4,}',
    caseSensitive: false,
  );
  static final _digit = RegExp(r'\d');
  static final _visible = RegExp(
    r'^(?:US\$|USD|COP|EUR|€|\$)|(?:COP|USD|EUR)$'
    r'|^\d{1,4}[/-]\d{1,2}[/-]\d{2,4}$|:',
    caseSensitive: false,
  );

  /// Fragmento que se puede guardar: sin saldos, números largos ni enlaces.
  static String mask(String cleaned) {
    final masked = cleaned
        .replaceAll(_link, '•••')
        .replaceAllMapped(
          _balance,
          (m) => '${m[1]}${m[2]!.replaceAll(_digit, '•')}',
        )
        .replaceAllMapped(
          _number,
          (m) =>
              _visible.hasMatch(m[0]!) ? m[0]! : m[0]!.replaceAll(_digit, '•'),
        )
        .replaceAll('\n', ' · ');
    return masked.length > maxSnippet
        ? masked.substring(0, maxSnippet)
        : masked;
  }

  static final _longNumber = RegExp(r'\d(?:[ .-]?\d){4,}');

  /// Comercio listo para guardar: sin números largos (cuentas, teléfonos).
  static String? cleanMerchant(String? raw) {
    if (raw == null) return null;
    var text = raw
        // "Nequi: Pedro" → "Pedro".
        .replaceFirst(RegExp(r'^.*:\s'), '')
        .replaceAllMapped(_longNumber, (m) => m[0]!.replaceAll(_digit, '•'))
        .replaceAll(_blank, ' ')
        .replaceAll(RegExp(r'^[\s.,;:\-"]+|[\s.,;:\-"]+$'), '');
    if (text.length > 60) text = text.substring(0, 60).trim();
    if (text.length < 2 || _notMerchant.hasMatch(fold(text))) return null;
    return text;
  }

  /// Lo que quedó en el lugar del comercio pero no lo es ("tu cuenta").
  static final _notMerchant = RegExp(
    r'^(?:tus?|sus?|la|una?|el|mi)\s+(?:cuentas?|cta|tarjetas?|producto|'
    r'ahorros?|llave)\b|^[\d\W•]+$',
  );
}

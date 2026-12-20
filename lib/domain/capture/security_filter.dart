import 'capture_text.dart';

/// Capa 0: qué mensajes se descartan sin guardar nada.
///
/// Un banco también habla de claves en sus consejos ("no compartas tu clave"),
/// así que la palabra sola no basta: tiene que haber un código de verdad, o
/// pedir una verificación. Los pagos rechazados tampoco son un movimiento.
abstract final class SecurityFilter {
  /// [cleaned]: el texto que entrega [CaptureText.clean].
  static bool isSensitive(String cleaned) {
    final text = CaptureText.fold(cleaned);
    return hasCode(text) ||
        _request.hasMatch(text) ||
        _rejected.hasMatch(text.replaceAll(_condition, ' '));
  }

  // ------------------------------------------------------------ códigos

  static const _codeWord =
      r'(?:\b(?:codigos?(?!\s+qr\b)|claves?|otps?|tokens?|pin|verificacion|'
      r'verification|code|contrasenas?|password|passcode|one.time)\b'
      // "No lo compartas": habla del número que acaba de dar.
      r'|\bl[oa]s?\s+compart\w+)';
  static final _word = RegExp(_codeWord);

  /// De 4 a 8 dígitos sueltos: 483920, 483-920, 4 8 3 9.
  static final _digits = RegExp(
    r'(?<!\w)(?:\d{4,8}|\d{3}[ -]\d{3}|\d(?: \d){3,7})(?!\w)',
  );

  /// Cuánto puede haber entre el código y la palabra que lo delata.
  static const _near = 80;

  /// ¿Hay un código cerca de "clave", "código", "OTP"…? Primero se quitan los
  /// números que se sabe que son otra cosa: importes, fechas, tarjetas,
  /// teléfonos, comprobantes y locales. [folded]: en minúsculas y sin tildes.
  static bool hasCode(String folded) {
    final words = _word.allMatches(folded);
    if (words.isEmpty) return false;
    var text = folded;
    for (final known in _knownNumbers) {
      text = text.replaceAll(known, _mark);
    }
    final near = _word.allMatches(text).toList();
    return _digits
        .allMatches(text)
        .any(
          (d) => near.any(
            (w) => d.start >= w.end
                ? d.start - w.end <= _near
                : w.start - d.end <= _near,
          ),
        );
  }

  /// Ocupa el lugar de un número conocido.
  static const _mark = ' ¤ ';

  static const _month = '(?:ene|feb|mar|abr|may|jun|jul|ago|sep|oct|nov|dic)';

  /// El nombre de un comercio, que no llega hasta un código.
  static const _name =
      '(?:(?!$_codeWord'
      r'|\b(?:con|desde|es|usa|use|ingresa|ingrese|digita|digite)\b)'
      r'[^.,;:\n¤]){0,40}?';

  /// "No.", "Nro", "#".
  static const _no = r'(?:(?:no|nro|num|numero)\b\.?|n[°º]|#)';

  /// En orden: los importes van antes que los comercios.
  static final _knownNumbers = [
    // Enlaces y correos.
    r'(?:https?://|www\.)\S+|\S+@\S+\.\S+|\b[\w-]+(?:\.[\w-]+)+/\S*',
    // Importes.
    r'(?:us\$|\busd|\bcop|\beur|€|\$)\s?\$?\s?\d'
        r"(?:[\d.,']*\d)?",
    r"\b\d(?:[\d.,']*\d)?\s?(?:cop|usd|eur|pesos|dolares|euros)\b",
    r'\b\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?\b',
    r'\b(?:valor|monto|importe|por)(?:\s+de)?\s*:?\s*\d(?:[\d.,]*\d)?\b',
    // Fechas y horas.
    r'\b20\d{6} \d{1,2}:\d{2}\b',
    r'\b\d{4}[/-]\d{1,2}[/-]\d{1,2}\b|\b\d{1,2}[/-]\d{1,2}[/-]\d{2,4}\b',
    '\\b\\d{1,2}[ -]?(?:de )?$_month[a-z]*\\.?,?[ -]?(?:del? )?\\d{4}\\b',
    '\\b$_month[a-z]*\\.? \\d{1,2},? (?:del? )?\\d{4}\\b',
    r'\bdel? 20\d{2}\b|\bfecha\s*:?\s*\d{8}\b',
    r'\b\d{1,2}:\d{2}(?::\d{2})?\b|\bhora\s*:?\s*\d{4}\b',
    // Teléfonos.
    r'\b01[ -]?8000(?:[ -]?\d+)*\b',
    r'\b(?:\d{3}[ -])?\d{3}[ -]\d{4}\b',
    r'\b(?:al|linea|telefonos?|tel|celular|cel|pbx)\b\.?:?\s*'
        r'(?:(?:nacional|gratuita|numero)\s+)?[#(]?\d+(?:[ ()-]+\d+)*\b',
    // Tarjetas y cuentas.
    r'(?:\*+|[•·●∙]+|\bx{2,}|\.{3,})\s?-?(?:\d{4}|0{2,}\d+|\d{9,})(?![\d*])',
    r'\b(?:terminad[oa]s?|finalizad[oa]s?|ending)\s+(?:en|in|con)\s+\d{4}\b',
    r'\b(?:tarjeta|producto|visa|mastercard|amex|cred|deb|tc|td|credito|'
        'debito)\\b\\.?[ -]*$_no?\\s*\\d{4}\\b',
    '\\b(?:cuenta|cta|ahorros|corriente)\\b\\.?[ -]*$_no?\\s*\\d{4,}\\b',
    // Comprobantes, salvo que digan que son un código ("código de aprobación").
    r'(?<!\b(?:codigo|cod\.?|clave|token|pin)\s+(?:de\s+)?(?:la\s+|tu\s+)?)'
        r'\b(?:ref|referencia|aprob|aprobacion|aut|autorizacion|comprobante|'
        'factura|recibo|cus|nit|terminal|convenio)\\b\\.?\\s*$_no?\\s*:?\\s*'
        r'\d{3,}\b',
    '\\b(?:transaccion|operacion|orden|pedido)\\s+$_no\\s*\\d{3,}\\b',
    // El número de un local o de un cajero: "en EXITO 0437".
    '¤\\s+en\\s+$_name\\b\\d{4,8}\\b(?!\\s+(?:es|como)\\b)',
    '\\b(?:cajero|atm|oficina|sucursal|corresponsal|tienda|local)\\b$_name'
        r'\b\d{4,8}\b(?!\s+(?:es|como)\b)',
  ].map(RegExp.new).toList();

  // ------------------------------------------- solicitudes de verificación

  /// "No ingreses la clave…" es un consejo, no una solicitud.
  static const _notAdvice =
      r'(?<!\b(?:no|nunca|jamas|ni|sin|evita)\s+(?:\w+\s+){0,2})';

  static const _operation =
      '(?:compra|pago|transaccion|operacion|retiro|transferencia)';

  /// Piden confirmar algo que todavía no pasó.
  static final _request = RegExp(
    '$_notAdvice\\b(?:'
    r'(?:ingresa|ingrese|digita|digite|usa|use|utiliza|utilice|introduce|'
    r'introduzca|escribe|escriba)\s+(?:(?:el|la|este|esta|siguiente)\s+){1,2}'
    r'(?:codigo(?!\s+qr\b)|clave|otp|token|pin|contrasena)\b'
    r'|para\s+(?:confirmar|autorizar|aprobar|completar|finalizar)\s+'
    '(?:la|tu|su|esta|el|este)\\s+$_operation\\b'
    r'|(?:verifica|verificar|valida|validar|confirma|confirmar)\s+(?:tu|su)\s+'
    r'(?:identidad|correo|celular|numero|dispositivo)\b'
    r'|(?:solicitaste|pediste)\s+(?:un|una|el|la|tu)\s+'
    r'(?:codigo|clave|token)\b'
    ')'
    r'|(?:^|[.:;!?¡¿,\n]\s*)(?:autoriza|autorice|aprueba|apruebe)\s+'
    '(?:la|tu|su|esta|el|este)\\s+$_operation\\b'
    r'|\bpendiente\s+(?:de|por)\s+(?:autorizacion|autorizar|aprobacion|'
    r'aprobar|confirmar|verificacion|verificar)\b'
    r'|\bestas\s+(?:intentando|realizando|haciendo)\s+(?:una|la|esta)\b'
    r'|\bsolicitud\s+de\s+(?:verificacion|autorizacion|aprobacion)\b',
  );

  // --------------------------------------------------- pagos rechazados

  static final _rejected = RegExp(
    r'\b(?:rechazad[oa]s?|declinad[oa]s?|declined|negad[oa]s?|'
    r'intentos?\s+fallidos?|fallid[oa]s?|'
    r'no\s+(?:fue\s+|es\s+)?(?:exitos[oa]|aprobad[oa]|autorizad[oa])|'
    r'(?:fondos|saldo|cupo)\s+insuficientes?)\b',
  );

  /// "Si no fue autorizada por ti, llámanos": un consejo, la compra sí pasó.
  static final _condition = RegExp(r'\b(?:si|ante|cualquier)\b[^.;:!?\n]*');
}

import '../institutions/institution.dart';
import '../institutions/institution_detector.dart';
import 'capture.dart';

/// ¿Este mensaje lo escribió un banco o una billetera, y no una persona?
///
/// Se pregunta antes de leer cualquier SMS (con plantillas o con reglas): un
/// mensaje personal como "Pedro te envio 50.000 para el regalo" usa las mismas
/// palabras que un banco. Los que no pasan se descartan sin guardar nada.
abstract final class BankSignal {
  /// Los bancos de Colombia escriben desde códigos de 3 a 6 cifras.
  static final _shortCode = RegExp(r'^\d{3,6}$');

  /// Palabras de banco. Bastan si no se sabe quién escribe.
  static final _words = RegExp(
    r'\b(?:banco|tarjeta|cuenta|cta|t\.?\s?cred|t\.?\s?deb|pse|cajero|'
    r'datafono|corresponsal|sucursal virtual)\b',
  );

  // Solo Colombia y las internacionales (D96).
  static final _institutions = [
    for (final i in Institutions.forMessages)
      // Nombres muy cortos o que también son comercios.
      if (!const {'nu', 'dale', 'rappipay', 'mercadopago'}.contains(i.id))
        normalizeName(i.name).replaceAll(' ', r'\s+'),
  ].join('|');
  static final _names = RegExp('\\b(?:$_institutions)\\b');

  /// Escrito como lo hace un banco: se presenta al empezar ("Bancolombia le
  /// informa"), o nombra una tarjeta o cuenta por sus últimos 4 dígitos. Una
  /// persona también dice "cuenta", "tarjeta" o "Nequi".
  static final _formal = RegExp(
    '^\\W*(?:banco\\b|(?:$_institutions)\\b)[^\\n]{0,30}?'
    r'(?::|\binforma\b|\ble\b)'
    r'|(?:\*+|[•·●∙]+|\bx{2,}|\.{3,})\s?\d{4}\b'
    r'|\b(?:terminad[oa]|finalizad[oa])\s+en\s+\d{4}\b'
    r'|\b(?:t\.?\s?cred|t\.?\s?deb|corresponsal|sucursal\s+virtual)\b',
  );

  /// [folded]: el texto en minúsculas y sin tildes.
  static bool isFromBank(RawCapture raw, String folded) {
    // Lo pegado lo eligió el usuario, y de las demás apps solo se escuchan
    // Google Wallet y los bancos que eligió.
    if (raw.source != CaptureSource.sms) return true;
    final sender = raw.sender?.trim() ?? '';
    if (isBankSender(sender)) return true;
    return sender.isEmpty
        ? _words.hasMatch(folded) || _names.hasMatch(folded)
        : _formal.hasMatch(folded);
  }

  /// Un código corto, o el nombre de un banco.
  static bool isBankSender(String sender) =>
      _shortCode.hasMatch(sender) || detectInstitution(sender).sure != null;
}

import '../../core/local_date.dart';
import '../../core/money/money.dart';

/// Lo que dice el código QR de una factura electrónica de la DIAN (D102).
///
/// El QR trae el resumen de la factura como texto, campo por campo
/// (`NumFac: …`, `NitFac: …`, `ValTolFac: …`, `CUFE: …`) y casi siempre el
/// enlace de consulta de la DIAN con el CUFE. Algunos solo traen ese enlace:
/// entonces se sabe qué factura es, pero no su valor, que la persona escribe.
final class DianInvoice {
  const DianInvoice({
    this.number,
    this.nit,
    this.buyerId,
    this.date,
    this.time,
    this.subtotal,
    this.tax,
    this.otherTaxes,
    this.total,
    this.cufe,
  });

  /// Número de la factura (con su prefijo), p. ej. `SETP990000002`.
  final String? number;

  /// NIT del comercio que vende, solo dígitos y sin dígito de verificación.
  final String? nit;

  /// Documento de quien compra, si viene.
  final String? buyerId;
  final LocalDate? date;

  /// Hora como viene, p. ej. `07:46:23-05:00`.
  final String? time;

  /// Valor antes de impuestos.
  final Money? subtotal;

  /// IVA.
  final Money? tax;

  /// Otros impuestos (impoconsumo…).
  final Money? otherTaxes;

  /// Lo que se pagó. Si el QR no lo trae, la suma de los tres anteriores.
  final Money? total;

  /// Código único de la factura (CUFE) o del documento (CUDE), en minúsculas.
  final String? cufe;

  /// Hay valor para llenar el gasto.
  bool get hasAmount => total?.isPositive ?? false;
}

abstract final class DianQr {
  /// Moneda de las facturas electrónicas de Colombia.
  static const currency = 'COP';

  /// Nombres con que llega cada campo (en minúsculas, sin espacios).
  static const _aliases = <String, List<String>>{
    'number': ['numfac', 'numerofactura', 'nofactura', 'numdoc', 'numds'],
    'date': ['fecfac', 'fechafactura', 'fecha', 'fecds'],
    'time': ['horfac', 'hora', 'hords'],
    'nit': ['nitfac', 'nitofe', 'nitemisor', 'nitvendedor', 'nit'],
    'buyer': ['docadq', 'nitadq', 'numadq'],
    'subtotal': ['valfac', 'valorfactura', 'valds'],
    'tax': ['valiva', 'iva'],
    'other': ['valotroim', 'valotrosimp', 'valotroimp'],
    'total': ['valtolfac', 'valtotfac', 'valtotal', 'valortotal', 'total'],
    'cufe': ['cufe', 'cude', 'cuds'],
  };

  static final _field = RegExp(
    r'([A-Za-zÁÉÍÓÚáéíóú][A-Za-zÁÉÍÓÚáéíóú ._]{1,24}?)\s*[:=]\s*',
  );

  /// Un CUFE o CUDE: un hash en hexadecimal (SHA-384 hoy, SHA-1 antes).
  static final _hash = RegExp(r'\b[0-9a-fA-F]{40,96}\b');

  /// Lee el texto de un QR. `null` si no parece de una factura electrónica.
  static DianInvoice? parse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final fields = <String, String>{..._fieldsOf(text), ..._queryOf(text)};
    String? value(String key) {
      for (final alias in _aliases[key]!) {
        final v = fields[alias]?.trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    // Un hash suelto solo cuenta si el QR habla de la DIAN o del CUFE.
    final cufe =
        _cufeOf(value('cufe')) ??
        (RegExp(
              'dian|cufe|cude|documentkey',
              caseSensitive: false,
            ).hasMatch(text)
            ? _cufeOf(text)
            : null);
    final subtotal = _money(value('subtotal'));
    final tax = _money(value('tax'));
    final other = _money(value('other'));
    var total = _money(value('total'));
    if (total == null && subtotal != null) {
      total =
          subtotal +
          (tax ?? const Money.zero(currency)) +
          (other ?? const Money.zero(currency));
    }
    final invoice = DianInvoice(
      number: value('number'),
      nit: _nitOf(value('nit')),
      buyerId: value('buyer'),
      date: _dateOf(value('date')),
      time: value('time'),
      subtotal: subtotal,
      tax: tax,
      otherTaxes: other,
      total: total,
      cufe: cufe,
    );
    // Sin CUFE, al menos el NIT y el valor: si no, es otro QR.
    if (cufe == null && (invoice.nit == null || !invoice.hasAmount)) {
      return null;
    }
    return invoice;
  }

  /// `Campo: valor` uno tras otro, en líneas o seguidos.
  static Map<String, String> _fieldsOf(String text) {
    final matches = _field.allMatches(text).toList();
    final result = <String, String>{};
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
      final key = m[1]!.toLowerCase().replaceAll(RegExp(r'[ ._]'), '');
      // Un enlace (https://…) no es un campo.
      if (key == 'https' || key == 'http') continue;
      result.putIfAbsent(key, () => text.substring(m.end, end).trim());
    }
    return result;
  }

  /// Los datos que vienen en el enlace (`?documentkey=…`).
  static Map<String, String> _queryOf(String text) {
    final link = RegExp(r'https?://\S+').firstMatch(text)?[0];
    final uri = link == null ? null : Uri.tryParse(link);
    if (uri == null) return const {};
    return {
      for (final MapEntry(:key, :value) in uri.queryParameters.entries)
        key.toLowerCase(): value,
      'cufe': ?uri.queryParameters['documentkey'],
    };
  }

  static String? _cufeOf(String? text) =>
      text == null ? null : _hash.firstMatch(text)?[0]?.toLowerCase();

  /// Solo dígitos; sin el dígito de verificación si viene con guion.
  static String? _nitOf(String? text) {
    if (text == null) return null;
    final main = text.split('-').first;
    final digits = main.replaceAll(RegExp(r'\D'), '');
    return digits.length >= 6 && digits.length <= 12 ? digits : null;
  }

  /// `2026-12-21`, `20261221`, `21/12/2026` o `2026-12-21T07:46:23`.
  static LocalDate? _dateOf(String? text) {
    if (text == null) return null;
    final iso = RegExp(r'(\d{4})-?(\d{2})-?(\d{2})').firstMatch(text);
    final dmy = RegExp(r'(\d{2})/(\d{2})/(\d{4})').firstMatch(text);
    try {
      if (dmy != null) {
        return LocalDate(
          int.parse(dmy[3]!),
          int.parse(dmy[2]!),
          int.parse(dmy[1]!),
        );
      }
      if (iso != null) {
        return LocalDate(
          int.parse(iso[1]!),
          int.parse(iso[2]!),
          int.parse(iso[3]!),
        );
      }
    } on Object {
      return null;
    }
    return null;
  }

  /// `1785000.00`, `1785000`, `1.785.000,00` o `$ 1,785,000.00`, en pesos.
  static Money? _money(String? text) {
    if (text == null) return null;
    final clean = text.replaceAll(RegExp(r'[^\d.,]'), '');
    if (clean.isEmpty) return null;
    final lastDot = clean.lastIndexOf('.');
    final lastComma = clean.lastIndexOf(',');
    final sep = lastDot > lastComma ? lastDot : lastComma;
    String whole;
    var cents = '00';
    // Hay decimales si después del último separador quedan uno o dos dígitos.
    if (sep >= 0 && clean.length - sep - 1 <= 2) {
      whole = clean.substring(0, sep);
      cents = clean.substring(sep + 1).padRight(2, '0');
    } else {
      whole = clean;
    }
    whole = whole.replaceAll(RegExp(r'[.,]'), '');
    if (whole.isEmpty) whole = '0';
    final minor = int.tryParse('$whole$cents');
    if (minor == null || minor <= 0) return null;
    return Money(minor, currency);
  }
}

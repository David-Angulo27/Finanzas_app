/// País de un banco o billetera (D96). Solo sirve para proponer las entidades
/// más conocidas de cada uno; no se guarda en ninguna cuenta.
final class Country {
  const Country(this.code, this.name, this.flag, this.currencyCode);

  /// Código ISO 3166-1 de dos letras.
  final String code;
  final String name;

  /// Bandera como emoji del teléfono, no una imagen.
  final String flag;

  /// Su moneda, del catálogo de monedas (D93).
  final String currencyCode;
}

abstract final class Countries {
  /// El de la mayoría de quienes usan Hoymoni hoy, y el único cuyos bancos
  /// se buscan en los mensajes (SMS).
  static const home = 'CO';

  static const all = [
    // Latinoamérica
    Country('CO', 'Colombia', '🇨🇴', 'COP'),
    Country('AR', 'Argentina', '🇦🇷', 'ARS'),
    Country('BO', 'Bolivia', '🇧🇴', 'BOB'),
    Country('BR', 'Brasil', '🇧🇷', 'BRL'),
    Country('CL', 'Chile', '🇨🇱', 'CLP'),
    Country('CR', 'Costa Rica', '🇨🇷', 'CRC'),
    Country('EC', 'Ecuador', '🇪🇨', 'USD'),
    Country('SV', 'El Salvador', '🇸🇻', 'USD'),
    Country('GT', 'Guatemala', '🇬🇹', 'GTQ'),
    Country('HN', 'Honduras', '🇭🇳', 'HNL'),
    Country('MX', 'México', '🇲🇽', 'MXN'),
    Country('NI', 'Nicaragua', '🇳🇮', 'NIO'),
    Country('PA', 'Panamá', '🇵🇦', 'PAB'),
    Country('PY', 'Paraguay', '🇵🇾', 'PYG'),
    Country('PE', 'Perú', '🇵🇪', 'PEN'),
    Country('DO', 'República Dominicana', '🇩🇴', 'DOP'),
    Country('UY', 'Uruguay', '🇺🇾', 'UYU'),
    Country('VE', 'Venezuela', '🇻🇪', 'VES'),
    // Norteamérica
    Country('US', 'Estados Unidos', '🇺🇸', 'USD'),
    Country('CA', 'Canadá', '🇨🇦', 'CAD'),
    // Europa
    Country('ES', 'España', '🇪🇸', 'EUR'),
    Country('DE', 'Alemania', '🇩🇪', 'EUR'),
    Country('FR', 'Francia', '🇫🇷', 'EUR'),
    Country('IT', 'Italia', '🇮🇹', 'EUR'),
    Country('PT', 'Portugal', '🇵🇹', 'EUR'),
    Country('NL', 'Países Bajos', '🇳🇱', 'EUR'),
    Country('GB', 'Reino Unido', '🇬🇧', 'GBP'),
    Country('CH', 'Suiza', '🇨🇭', 'CHF'),
    Country('SE', 'Suecia', '🇸🇪', 'SEK'),
    Country('NO', 'Noruega', '🇳🇴', 'NOK'),
    Country('DK', 'Dinamarca', '🇩🇰', 'DKK'),
    Country('PL', 'Polonia', '🇵🇱', 'PLN'),
    Country('CZ', 'Chequia', '🇨🇿', 'CZK'),
    Country('HU', 'Hungría', '🇭🇺', 'HUF'),
    Country('RO', 'Rumania', '🇷🇴', 'RON'),
  ];

  /// El país con ese [code]; `null` si no está.
  static Country? byCode(String? code) {
    for (final c in all) {
      if (c.code == code) return c;
    }
    return null;
  }

  /// El país que se propone con esa moneda principal: el dólar, Estados
  /// Unidos; el euro, España. Con una moneda sin país, Colombia.
  static Country forCurrency(String currencyCode) => switch (currencyCode) {
    'USD' => byCode('US')!,
    'EUR' => byCode('ES')!,
    _ => all.firstWhere(
      (c) => c.currencyCode == currencyCode,
      orElse: () => byCode(home)!,
    ),
  };
}

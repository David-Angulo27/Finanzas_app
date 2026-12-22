/// Moneda soportada por la aplicación.
///
/// [minorUnits] sigue la norma ISO 4217 (cuántos dígitos tiene la unidad
/// mínima: COP = 2 → centavos). Todos los importes se guardan como enteros en
/// esa unidad mínima, de modo que nunca se usan decimales en coma flotante.
///
/// [displayDecimals] es cuántos decimales se muestran normalmente. En COP los
/// centavos casi no se usan, así que se muestran 0, salvo que el importe
/// realmente tenga centavos (ver `MoneyFormatter`).
/// Región de una moneda, para agruparlas al elegir.
enum CurrencyRegion {
  latinAmerica('Latinoamérica'),
  northAmerica('Norteamérica'),
  europe('Europa');

  const CurrencyRegion(this.label);

  final String label;
}

final class Currency {
  const Currency({
    required this.code,
    required this.name,
    required this.symbol,
    required this.minorUnits,
    required this.displayDecimals,
    required this.region,
    required this.flag,
  });

  final String code;
  final String name;
  final String symbol;
  final int minorUnits;
  final int displayDecimals;
  final CurrencyRegion region;

  /// Bandera del país (D94), como emoji del teléfono: no es una imagen de
  /// terceros. El euro usa la de la Unión Europea.
  final String flag;

  /// Factor para pasar de unidad mayor a unidad mínima (10^minorUnits).
  int get minorFactor {
    var f = 1;
    for (var i = 0; i < minorUnits; i++) {
      f *= 10;
    }
    return f;
  }

  /// Unidad mínima que se muestra normalmente, en unidades mínimas: en COP
  /// (2 dígitos, se muestran 0) es 100 = un peso entero. Se usa para repartir
  /// importes sin generar centavos que el usuario no ve.
  int get visibleUnit {
    var f = 1;
    for (var i = 0; i < minorUnits - displayDecimals; i++) {
      f *= 10;
    }
    return f;
  }

  @override
  bool operator ==(Object other) => other is Currency && other.code == code;

  @override
  int get hashCode => code.hashCode;

  @override
  String toString() => code;
}

/// Catálogo (D93): Latinoamérica, Norteamérica y Europa. COP es la moneda
/// principal propuesta. Los decimales siguen ISO 4217 (CLP y PYG no tienen).
abstract final class Currencies {
  static const cop = Currency(
    code: 'COP',
    name: 'Peso colombiano',
    symbol: r'$',
    minorUnits: 2,
    displayDecimals: 0,
    region: CurrencyRegion.latinAmerica,
    flag: '🇨🇴',
  );
  static const usd = Currency(
    code: 'USD',
    name: 'Dólar estadounidense',
    symbol: r'US$',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.northAmerica,
    flag: '🇺🇸',
  );
  static const eur = Currency(
    code: 'EUR',
    name: 'Euro',
    symbol: '€',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇪🇺',
  );
  static const ars = Currency(
    code: 'ARS',
    name: 'Peso argentino',
    symbol: r'AR$',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇦🇷',
  );
  static const bob = Currency(
    code: 'BOB',
    name: 'Boliviano',
    symbol: 'Bs',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇧🇴',
  );
  static const brl = Currency(
    code: 'BRL',
    name: 'Real brasileño',
    symbol: r'R$',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇧🇷',
  );
  static const clp = Currency(
    code: 'CLP',
    name: 'Peso chileno',
    symbol: r'CLP$',
    minorUnits: 0,
    displayDecimals: 0,
    region: CurrencyRegion.latinAmerica,
    flag: '🇨🇱',
  );
  static const crc = Currency(
    code: 'CRC',
    name: 'Colón costarricense',
    symbol: '₡',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇨🇷',
  );
  static const dop = Currency(
    code: 'DOP',
    name: 'Peso dominicano',
    symbol: r'RD$',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇩🇴',
  );
  static const gtq = Currency(
    code: 'GTQ',
    name: 'Quetzal guatemalteco',
    symbol: 'Q',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇬🇹',
  );
  static const hnl = Currency(
    code: 'HNL',
    name: 'Lempira hondureño',
    symbol: 'L',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇭🇳',
  );
  static const mxn = Currency(
    code: 'MXN',
    name: 'Peso mexicano',
    symbol: r'MX$',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇲🇽',
  );
  static const nio = Currency(
    code: 'NIO',
    name: 'Córdoba nicaragüense',
    symbol: r'C$',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇳🇮',
  );
  static const pab = Currency(
    code: 'PAB',
    name: 'Balboa panameño',
    symbol: 'B/.',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇵🇦',
  );
  static const pen = Currency(
    code: 'PEN',
    name: 'Sol peruano',
    symbol: 'S/',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇵🇪',
  );
  static const pyg = Currency(
    code: 'PYG',
    name: 'Guaraní paraguayo',
    symbol: '₲',
    minorUnits: 0,
    displayDecimals: 0,
    region: CurrencyRegion.latinAmerica,
    flag: '🇵🇾',
  );
  static const uyu = Currency(
    code: 'UYU',
    name: 'Peso uruguayo',
    symbol: r'UY$',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇺🇾',
  );
  static const ves = Currency(
    code: 'VES',
    name: 'Bolívar venezolano',
    symbol: 'Bs.S',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.latinAmerica,
    flag: '🇻🇪',
  );
  static const cad = Currency(
    code: 'CAD',
    name: 'Dólar canadiense',
    symbol: r'CA$',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.northAmerica,
    flag: '🇨🇦',
  );
  static const gbp = Currency(
    code: 'GBP',
    name: 'Libra esterlina',
    symbol: '£',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇬🇧',
  );
  static const chf = Currency(
    code: 'CHF',
    name: 'Franco suizo',
    symbol: 'CHF',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇨🇭',
  );
  static const sek = Currency(
    code: 'SEK',
    name: 'Corona sueca',
    symbol: 'SEK',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇸🇪',
  );
  static const nok = Currency(
    code: 'NOK',
    name: 'Corona noruega',
    symbol: 'NOK',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇳🇴',
  );
  static const dkk = Currency(
    code: 'DKK',
    name: 'Corona danesa',
    symbol: 'DKK',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇩🇰',
  );
  static const pln = Currency(
    code: 'PLN',
    name: 'Esloti polaco',
    symbol: 'zł',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇵🇱',
  );
  static const czk = Currency(
    code: 'CZK',
    name: 'Corona checa',
    symbol: 'Kč',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇨🇿',
  );
  static const huf = Currency(
    code: 'HUF',
    name: 'Forinto húngaro',
    symbol: 'Ft',
    minorUnits: 2,
    displayDecimals: 0,
    region: CurrencyRegion.europe,
    flag: '🇭🇺',
  );
  static const ron = Currency(
    code: 'RON',
    name: 'Leu rumano',
    symbol: 'lei',
    minorUnits: 2,
    displayDecimals: 2,
    region: CurrencyRegion.europe,
    flag: '🇷🇴',
  );

  /// En el orden en que se muestran: COP, USD y EUR primero (las de
  /// siempre), luego el resto por región.
  static const all = [
    cop,
    usd,
    eur,
    ars,
    bob,
    brl,
    clp,
    crc,
    dop,
    gtq,
    hnl,
    mxn,
    nio,
    pab,
    pen,
    pyg,
    uyu,
    ves,
    cad,
    gbp,
    chf,
    sek,
    nok,
    dkk,
    pln,
    czk,
    huf,
    ron,
  ];

  /// De la que menos vale a la que más, según las tasas del 22-dic-2026. Solo
  /// decide cómo se escribe una tasa ("1 USD = 3.400 COP", no al revés), y
  /// los movimientos guardan sus tasas en ese sentido: **nunca reordenar** ni
  /// insertar en medio una moneda que ya exista; las nuevas se agregan donde
  /// les toque sin mover el orden de las que ya estaban entre sí. COP, USD y
  /// EUR conservan el orden que tenían antes de D93.
  static const _strength = [
    'PYG',
    'COP',
    'ARS',
    'CLP',
    'VES',
    'CRC',
    'HUF',
    'DOP',
    'UYU',
    'NIO',
    'HNL',
    'CZK',
    'MXN',
    'BOB',
    'SEK',
    'NOK',
    'GTQ',
    'DKK',
    'BRL',
    'RON',
    'PLN',
    'PEN',
    'CAD',
    'USD',
    'PAB',
    'EUR',
    'CHF',
    'GBP',
  ];

  /// Posición de [code] en el orden de valor (ver [_strength]).
  static int strengthOf(String code) {
    final i = _strength.indexOf(code);
    if (i < 0) {
      throw ArgumentError.value(code, 'code', 'Moneda no soportada');
    }
    return i;
  }

  static bool isSupported(String code) => _strength.contains(code);

  static Currency byCode(String code) => all.firstWhere(
    (c) => c.code == code,
    orElse: () =>
        throw ArgumentError.value(code, 'code', 'Moneda no soportada'),
  );
}

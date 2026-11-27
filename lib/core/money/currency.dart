/// Moneda soportada por la aplicación.
///
/// [minorUnits] sigue la norma ISO 4217 (cuántos dígitos tiene la unidad
/// mínima: COP = 2 → centavos). Todos los importes se guardan como enteros en
/// esa unidad mínima, de modo que nunca se usan decimales en coma flotante.
///
/// [displayDecimals] es cuántos decimales se muestran normalmente. En COP los
/// centavos casi no se usan, así que se muestran 0, salvo que el importe
/// realmente tenga centavos (ver `MoneyFormatter`).
final class Currency {
  const Currency({
    required this.code,
    required this.name,
    required this.symbol,
    required this.minorUnits,
    required this.displayDecimals,
  });

  final String code;
  final String name;
  final String symbol;
  final int minorUnits;
  final int displayDecimals;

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

/// Catálogo inicial. COP es la moneda principal; USD y EUR quedan preparados.
abstract final class Currencies {
  static const cop = Currency(
    code: 'COP',
    name: 'Peso colombiano',
    symbol: r'$',
    minorUnits: 2,
    displayDecimals: 0,
  );
  static const usd = Currency(
    code: 'USD',
    name: 'Dólar estadounidense',
    symbol: r'US$',
    minorUnits: 2,
    displayDecimals: 2,
  );
  static const eur = Currency(
    code: 'EUR',
    name: 'Euro',
    symbol: '€',
    minorUnits: 2,
    displayDecimals: 2,
  );

  static const all = [cop, usd, eur];

  static Currency byCode(String code) => all.firstWhere(
    (c) => c.code == code,
    orElse: () =>
        throw ArgumentError.value(code, 'code', 'Moneda no soportada'),
  );
}

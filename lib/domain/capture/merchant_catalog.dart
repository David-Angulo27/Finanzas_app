import '../invoices/invoice_repository.dart';
import 'merchant_names.dart';

/// Categoría habitual de los comercios más comunes en Colombia. Solo se usa
/// para sugerir; lo que el usuario pide recordar siempre manda.
abstract final class MerchantCatalog {
  /// Nombre de la categoría inicial (`DefaultCategories`) → comercios.
  static const _byCategory = {
    'Alimentación': [
      'd1', 'ara', 'exito', 'olimpica', 'carulla', 'jumbo', 'metro', //
      'makro',
      'alkosto mercado',
      'surtimax',
      'super inter',
      'isimo',
      'zapatoca',
      'mercado zapatoca', 'la vaquita', 'justo y bueno', 'pricesmart',
      'mcdonalds',
      'burger king',
      'kfc',
      'el corral',
      'frisby',
      'crepes y waffles',
      'crepes waffles',
      'subway',
      'dominos',
      'papa johns',
      'juan valdez',
      'tostao',
      'starbucks', 'dunkin', 'oma', 'sandwich qbano', 'kokoriko', 'presto',
      'rappi', 'uber eats', 'didi food', 'oxxo',
    ],
    'Transporte': [
      'uber', 'didi', 'cabify', 'indrive', 'picap', 'yango', 'transmilenio', //
      'tullave', 'tu llave', 'metro de medellin', 'civica', 'sitp', 'terpel',
      'primax', 'biomax', 'esso', 'mobil', 'texaco', 'petrobras', 'flypass',
      'avianca',
      'latam',
      'wingo',
      'satena',
      'jetsmart',
      'redbus',
      'parqueadero',
      'parking',
    ],
    'Servicios': [
      'claro',
      'movistar',
      'tigo',
      'wom',
      'etb',
      'virgin mobile',
      'movil exito', //
      'enel',
      'codensa',
      'epm',
      'vanti',
      'acueducto',
      'emcali',
      'air e',
      'afinia',
      'triple a', 'celsia', 'essa', 'surtigas', 'gases de occidente', 'directv',
      'starlink', 'google one', 'icloud', 'apple com bill',
    ],
    'Entretenimiento': [
      'netflix', 'spotify', 'disney', 'disney plus', 'hbo', 'hbo max', 'max', //
      'prime video', 'amazon prime', 'youtube', 'youtubepremium', 'crunchyroll',
      'paramount', 'deezer', 'steam', 'steamgames', 'playstation', 'xbox',
      'nintendo', 'cine colombia', 'cinecolombia', 'cinemark', 'royal films',
      'procinal', 'tuboleta', 'eticket', 'taquilla live',
    ],
    'Salud': [
      'farmatodo', 'cruz verde', 'drogas la rebaja', 'la rebaja', 'locatel', //
      'audifarma', 'cafam drogueria', 'drogueria', 'drogueria colsubsidio',
      'colsanitas', 'sanitas', 'compensar eps', 'sura eps', 'nueva eps',
      'bodytech', 'smart fit', 'smartfit',
    ],
    'Educación': [
      'udemy', 'coursera', 'platzi', 'duolingo', 'icetex', 'panamericana', //
      'universidad', 'colegio', 'smart academy', 'open english',
    ],
    'Compras': [
      'falabella',
      'mercado libre',
      'mercadolibre',
      'amazon',
      'temu',
      'shein', //
      'aliexpress', 'homecenter', 'easy', 'ikea', 'alkosto', 'ktronix', 'zara',
      'h m', 'arturo calle', 'koaj', 'studio f', 'tennis', 'adidas', 'nike',
      'decathlon', 'miniso', 'ishop', 'flamingo', 'dollarcity', 'linio',
    ],
    'Vivienda': ['arriendo', 'administracion edificio', 'inmobiliaria'],
  };

  /// Del nombre más largo al más corto: "uber eats" antes que "uber".
  static final List<({String name, String category})> _all = [
    for (final MapEntry(:key, :value) in _byCategory.entries)
      for (final name in value) (name: name, category: key),
  ]..sort((a, b) => b.name.length.compareTo(a.name.length));

  /// Categoría habitual del comercio [merchantKey] (ya normalizado).
  static String? categoryOf(String merchantKey) {
    for (final m in _all) {
      if (' $merchantKey '.contains(' ${m.name} ')) return m.category;
    }
    // "SPOTIFYCO", "MERCADOLIBRE": pegados y con algo más.
    final joined = merchantKey.replaceAll(' ', '');
    for (final m in _all) {
      final name = m.name.replaceAll(' ', '');
      if (name.length >= 6 && joined.startsWith(name)) return m.category;
    }
    return null;
  }
}

/// Lo que el usuario pidió recordar de un comercio.
final class MerchantRule {
  const MerchantRule({
    required this.merchantKey,
    required this.name,
    this.categoryId,
    this.accountId,
  });

  final String merchantKey;
  final String name;
  final String? categoryId;
  final String? accountId;

  /// La regla de ese comercio: la exacta o, si no hay, la más parecida.
  static MerchantRule? find(Iterable<MerchantRule> rules, String merchantKey) {
    MerchantRule? best;
    var score = MerchantNames.same - 1;
    for (final r in rules) {
      // Las reglas de un NIT (facturas, D102) no se mezclan con los nombres.
      if (InvoiceRules.isNitKey(r.merchantKey) !=
          InvoiceRules.isNitKey(merchantKey)) {
        continue;
      }
      final s = r.merchantKey == merchantKey
          ? 101
          : MerchantNames.similarity(r.merchantKey, merchantKey);
      if (s > score) {
        best = r;
        score = s;
      }
    }
    return best;
  }
}

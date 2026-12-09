// Verificar que los nombres sigan vigentes antes de cada publicación. Solo texto: no agregar logos.

/// Los 12 colores propios de Hoymoni para cuentas y tarjetas (D63). Se guarda
/// el nombre; los tonos están en `app/theme/look_palette.dart`.
enum LookColor {
  violeta('Violeta'),
  uva('Uva'),
  noche('Noche'),
  grafito('Grafito'),
  sol('Sol'),
  carmesi('Carmesí'),
  coral('Coral'),
  marino('Marino'),
  cielo('Cielo'),
  esmeralda('Esmeralda'),
  lima('Lima'),
  turquesa('Turquesa');

  const LookColor(this.label);

  final String label;

  /// El color guardado; `null` si no hay o ya no existe.
  static LookColor? parse(String? name) => values.asNameMap()[name];
}

/// Franquicia de una tarjeta. Solo se muestra como texto, nunca con logo.
enum CardNetwork {
  visa('Visa', ['visa']),
  mastercard('Mastercard', ['mastercard', 'master card', 'master']),
  amex('American Express', ['american express', 'amex']),
  diners('Diners Club', ['diners club', 'diners']),
  other('Otra', []);

  const CardNetwork(this.label, this.aliases);

  final String label;
  final List<String> aliases;

  static CardNetwork? parse(String? name) => values.asNameMap()[name];
}

enum InstitutionKind { bank, wallet }

/// Banco o billetera del catálogo. Es solo una referencia para identificar
/// una cuenta: sin logos y sin ninguna relación con la entidad.
final class Institution {
  const Institution(
    this.id,
    this.name,
    this.kind,
    this.initials,
    this.color, {
    this.aliases = const [],
    this.commonAliases = const [],
    this.international = false,
  });

  final String id;
  final String name;
  final InstitutionKind kind;

  /// `null` si sus iniciales coinciden con su propio logo: se usa el ícono
  /// genérico de su tipo.
  final String? initials;
  final LookColor color;

  /// Formas de escribirla (además de [name]).
  final List<String> aliases;

  /// Alias que también son palabras o nombres corrientes ("popular", "davi"):
  /// dentro de un texto más largo, la app pregunta en vez de suponer.
  final List<String> commonAliases;
  final bool international;
}

abstract final class Institutions {
  static const _bank = InstitutionKind.bank;
  static const _wallet = InstitutionKind.wallet;

  static const all = [
    // Colombia
    Institution(
      'bancolombia',
      'Bancolombia',
      _bank,
      'BC',
      LookColor.noche,
      aliases: ['banco colombia', 'bancol', 'bc'],
    ),
    Institution(
      'nequi',
      'Nequi',
      _wallet,
      'NQ',
      LookColor.violeta,
      aliases: ['neki', 'nequy'],
    ),
    Institution(
      'daviplata',
      'Daviplata',
      _wallet,
      'DP',
      LookColor.carmesi,
      aliases: ['davi plata'],
    ),
    Institution(
      'davivienda',
      'Davivienda',
      _bank,
      'DV',
      LookColor.carmesi,
      aliases: ['davi vienda'],
      commonAliases: ['davi'],
    ),
    Institution(
      'bogota',
      'Banco de Bogotá',
      _bank,
      'BB',
      LookColor.marino,
      aliases: ['banco bogota', 'bdb'],
      commonAliases: ['bogota'],
    ),
    Institution(
      'bbva',
      'BBVA Colombia',
      _bank,
      'BV',
      LookColor.cielo,
      aliases: ['bbva'],
    ),
    Institution(
      'occidente',
      'Banco de Occidente',
      _bank,
      'BO',
      LookColor.marino,
      aliases: ['banco occidente'],
      commonAliases: ['occidente'],
    ),
    Institution(
      'popular',
      'Banco Popular',
      _bank,
      'BP',
      LookColor.esmeralda,
      commonAliases: ['popular'],
    ),
    Institution(
      'avvillas',
      'Banco AV Villas',
      _bank,
      'AV',
      LookColor.coral,
      aliases: ['av villas', 'avvillas'],
    ),
    Institution(
      'cajasocial',
      'Banco Caja Social',
      _bank,
      'CS',
      LookColor.cielo,
      aliases: ['caja social', 'bcsc'],
    ),
    Institution(
      'falabella',
      'Banco Falabella',
      _bank,
      'BF',
      LookColor.esmeralda,
      aliases: ['falabella', 'cmr'],
    ),
    Institution(
      'agrario',
      'Banco Agrario',
      _bank,
      'BA',
      LookColor.esmeralda,
      commonAliases: ['agrario'],
    ),
    Institution(
      'nu',
      'Nu',
      _bank,
      null,
      LookColor.uva,
      aliases: ['nubank', 'nu bank', 'new bank', 'newbank', 'nu colombia'],
    ),
    Institution(
      'lulo',
      'Lulo Bank',
      _bank,
      'LB',
      LookColor.lima,
      aliases: ['lulobank'],
      commonAliases: ['lulo'],
    ),
    Institution(
      'rappipay',
      'RappiPay',
      _wallet,
      'RP',
      LookColor.coral,
      aliases: ['rappi pay', 'rappi'],
    ),
    Institution(
      'movii',
      'Movii',
      _wallet,
      'MV',
      LookColor.turquesa,
      commonAliases: ['movi'],
    ),
    Institution(
      'dale',
      'dale!',
      _wallet,
      'DA',
      LookColor.grafito,
      commonAliases: ['dale'],
    ),
    // Internacional
    Institution(
      'paypal',
      'PayPal',
      _wallet,
      null,
      LookColor.marino,
      aliases: ['pay pal'],
      international: true,
    ),
    Institution(
      'wise',
      'Wise',
      _wallet,
      'WI',
      LookColor.lima,
      aliases: ['transferwise'],
      international: true,
    ),
    Institution(
      'revolut',
      'Revolut',
      _bank,
      'RV',
      LookColor.noche,
      international: true,
    ),
    Institution(
      'payoneer',
      'Payoneer',
      _wallet,
      'PY',
      LookColor.coral,
      international: true,
    ),
    Institution(
      'global66',
      'Global66',
      _wallet,
      'GL',
      LookColor.cielo,
      aliases: ['global 66'],
      international: true,
    ),
  ];

  /// La entidad con ese [id]; `null` si no hay o ya no está en el catálogo.
  static Institution? byId(String? id) {
    if (id == null) return null;
    for (final i in all) {
      if (i.id == id) return i;
    }
    return null;
  }
}

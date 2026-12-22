import 'country.dart';
import 'institution_catalog.dart';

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
    this.country = Countries.home,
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

  /// País (D96), o `null` si funciona en muchos (PayPal, Wise…).
  final String? country;

  bool get international => country == null;
}

abstract final class Institutions {
  static const _bank = InstitutionKind.bank;
  static const _wallet = InstitutionKind.wallet;

  /// Todas: Colombia, las internacionales y las de los demás países.
  static const all = [..._local, ...foreignInstitutions];

  /// Las que se buscan en los mensajes del banco (SMS): solo Colombia y las
  /// internacionales. Un nombre de banco de otro país podría hacer pasar por
  /// bancario un mensaje cualquiera.
  static const forMessages = _local;

  static const _local = [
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
      // Scotiabank Colpatria pasó a DAVIbank y se integró a Davivienda (2026).
      aliases: [
        'davi vienda',
        'davibank',
        'colpatria',
        'scotiabank colpatria',
        'scotiabank',
      ],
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
    Institution(
      'fna',
      'Fondo Nacional del Ahorro',
      _bank,
      'FN',
      LookColor.esmeralda,
      aliases: ['fna', 'fondo nacional de ahorro'],
    ),
    Institution(
      'gnb',
      'Banco GNB Sudameris',
      _bank,
      'GS',
      LookColor.sol,
      aliases: ['gnb sudameris', 'sudameris'],
    ),
    Institution(
      'itau',
      'Itaú Colombia',
      _bank,
      'IT',
      LookColor.coral,
      aliases: ['itau', 'banco itau'],
    ),
    Institution(
      'pichincha',
      'Banco Pichincha',
      _bank,
      'PI',
      LookColor.sol,
      aliases: ['pichincha'],
    ),
    Institution(
      'pibank',
      'Pibank',
      _bank,
      'PB',
      LookColor.sol,
      aliases: ['pi bank'],
    ),
    Institution(
      'serfinanza',
      'Banco Serfinanza',
      _bank,
      'SF',
      LookColor.marino,
      aliases: ['serfinanza'],
    ),
    Institution(
      'finandina',
      'Banco Finandina',
      _bank,
      'FD',
      LookColor.cielo,
      aliases: ['finandina'],
    ),
    Institution(
      'bancoomeva',
      'Bancoomeva',
      _bank,
      'BM',
      LookColor.esmeralda,
      aliases: ['coomeva'],
    ),
    Institution('bancamia', 'Bancamía', _bank, 'BI', LookColor.carmesi),
    Institution('bancow', 'Banco W', _bank, 'BW', LookColor.coral),
    Institution(
      'mundomujer',
      'Banco Mundo Mujer',
      _bank,
      'MM',
      LookColor.carmesi,
      aliases: ['mundo mujer'],
    ),
    Institution(
      'mibanco',
      'Mibanco',
      _bank,
      'MI',
      // Sin "mi banco": es como muchos llaman a su cuenta.
      LookColor.esmeralda,
    ),
    Institution(
      'coopcentral',
      'Banco Coopcentral',
      _bank,
      'CC',
      LookColor.esmeralda,
      aliases: ['coopcentral'],
    ),
    Institution(
      'confiar',
      'Confiar Cooperativa Financiera',
      _bank,
      'CF',
      LookColor.sol,
      commonAliases: ['confiar'],
    ),
    Institution('uala', 'Ualá', _wallet, 'UA', LookColor.cielo),
    Institution('powwi', 'Powwi', _wallet, 'PW', LookColor.violeta),
    // Internacional
    Institution(
      'mercadopago',
      'Mercado Pago',
      _wallet,
      'MP',
      LookColor.cielo,
      aliases: ['mercadopago'],
      country: null,
    ),
    Institution(
      'paypal',
      'PayPal',
      _wallet,
      null,
      LookColor.marino,
      aliases: ['pay pal'],
      country: null,
    ),
    Institution(
      'wise',
      'Wise',
      _wallet,
      'WI',
      LookColor.lima,
      aliases: ['transferwise'],
      country: null,
    ),
    Institution(
      'revolut',
      'Revolut',
      _bank,
      'RV',
      LookColor.noche,
      country: null,
    ),
    Institution(
      'payoneer',
      'Payoneer',
      _wallet,
      'PY',
      LookColor.coral,
      country: null,
    ),
    Institution(
      'global66',
      'Global66',
      _wallet,
      'GL',
      LookColor.cielo,
      aliases: ['global 66'],
      country: null,
    ),
  ];

  /// Las de ese país y las internacionales: las que se proponen y se
  /// reconocen al escribir el nombre de una cuenta.
  static List<Institution> forCountry(String country) => [
    for (final i in all)
      if (i.country == country || i.international) i,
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

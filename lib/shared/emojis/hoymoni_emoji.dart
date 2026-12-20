/// Dibujos propios de Hoymoni (D83). Se ven igual en Android y en iPhone,
/// que traen cada uno sus propios emojis.
///
/// En la base de datos se sigue guardando el emoji de siempre: aquí solo se
/// decide con qué dibujo se muestra. Así las categorías que ya existen, las
/// copias de seguridad y las notificaciones (que solo admiten texto) siguen
/// funcionando igual. Un emoji que no esté aquí se ve como el del teléfono.
///
/// Las imágenes salen de `tool/emoji_images.dart`. El orden es el de la lista
/// para elegir.
enum HoymoniEmoji {
  alimentacion('🍽️', 'Alimentación', also: ['🍴']),
  mercado('🛒', 'Mercado'),
  restaurante('🍔', 'Restaurante'),
  comidaRapida('🍕', 'Comida rápida'),
  cafe('☕', 'Café'),
  panaderia('🍞', 'Panadería'),
  frutasVerduras('🍎', 'Frutas y verduras'),
  domicilios('🚚', 'Domicilios'),

  transporte('🚌', 'Transporte'),
  carro('🚗', 'Carro', also: ['🚙']),
  gasolina('⛽', 'Gasolina'),
  moto('🏍️', 'Moto'),
  taxi('🚕', 'Taxi'),
  bicicleta('🚲', 'Bicicleta'),
  parqueadero('🅿️', 'Parqueadero'),
  peajes('🛣️', 'Peajes'),
  mantenimientoCarro('🔧', 'Mantenimiento'),
  multas('🚧', 'Multas'),

  vivienda('🏠', 'Vivienda', also: ['🏡']),
  arriendoRecibido('🔑', 'Arriendo'),
  servicios('💡', 'Servicios'),
  agua('💧', 'Agua'),
  luz('⚡', 'Luz'),
  gas('🔥', 'Gas'),
  internetCelular('📱', 'Internet y celular'),
  aseo('🧹', 'Aseo'),
  lavanderia('🧺', 'Lavandería'),
  muebles('🛋️', 'Muebles'),
  electrodomesticos('🔌', 'Electrodomésticos'),

  salud('🩺', 'Salud'),
  medico('🏥', 'Médico'),
  farmacia('💊', 'Farmacia'),
  seguros('🛡️', 'Seguros'),
  gimnasio('🏋️', 'Gimnasio'),
  deportes('🏀', 'Deportes'),
  cuidadoPersonal('🧴', 'Cuidado personal'),
  peluqueria('✂️', 'Peluquería', also: ['💇']),

  familia('👨‍👩‍👧', 'Familia', also: ['👪']),
  hijos('👶', 'Hijos'),
  amigos('🤝', 'Amigos'),
  amor('❤️', 'Amor'),
  mascotas('🐶', 'Mascotas', also: ['🐕']),
  veterinario('🐾', 'Veterinario'),

  educacion('📚', 'Educación', also: ['🎓']),
  programacion('💻', 'Programación'),
  tecnologia('🎧', 'Tecnología'),

  entretenimiento('🎬', 'Entretenimiento'),
  cine('🍿', 'Cine'),
  videojuegos('🎮', 'Videojuegos'),
  musica('🎵', 'Música'),
  conciertos('🎤', 'Conciertos'),
  suscripciones('📺', 'Suscripciones'),
  viajes('✈️', 'Viajes'),
  hotel('🏨', 'Hotel'),

  compras('🛍️', 'Compras'),
  ropa('👕', 'Ropa'),
  regalos('🎁', 'Regalos'),
  donaciones('💝', 'Donaciones'),

  salario('💼', 'Salario'),
  negocio('🏢', 'Negocio'),
  ventas('🏷️', 'Ventas'),
  freelance('📝', 'Freelance'),
  prima('⭐', 'Prima'),
  propinas('💟', 'Propinas'),
  dineroRecibido('🧧', 'Dinero recibido'),
  efectivo('💵', 'Efectivo'),
  monedas('🪙', 'Monedas'),
  prestamo('💰', 'Bolsa de dinero'),
  ahorro('🐷', 'Ahorro', also: ['🐖']),
  metaCumplida('🏆', 'Meta cumplida'),
  inversiones('📈', 'Inversiones'),
  cdt('📜', 'CDT'),
  cesantias('🔐', 'Cesantías'),
  pension('⏳', 'Pensión'),

  banco('🏛️', 'Banco'),
  cuotaManejo('💳', 'Cuota de manejo'),
  intereses('🏦', 'Intereses'),
  impuestos('🧾', 'Impuestos'),
  reembolsos('🔄', 'Reembolsos'),
  recurrente('📅', 'Recurrente'),
  otros('📦', 'Otros'),

  // No se ofrecen para categorías: la app usa algunos para cuentas y
  // movimientos. La tarjeta verde no se usa: sus dos círculos recuerdan el
  // logo de una franquicia (D63).
  tarjetaCredito(null, 'Tarjeta de crédito'),
  billetera(null, 'Billetera'),
  billeteraDigital(null, 'Billetera digital'),
  transferencia(null, 'Transferencia'),
  transferenciaMovil(null, 'Transferencia móvil'),
  alertaPresupuesto(null, 'Alerta');

  const HoymoniEmoji(this.emoji, this.label, {this.also = const []});

  /// El que se guarda en la categoría; `null` si no es para categorías.
  final String? emoji;

  /// Nombre del dibujo, para la lista de elegir y el lector de pantalla.
  final String label;

  /// Otros emojis que se muestran con este mismo dibujo.
  final List<String> also;

  /// Los que se pueden elegir para una categoría.
  static final List<HoymoniEmoji> forCategories = [
    for (final e in values)
      if (e.emoji != null) e,
  ];

  String asset({required bool dark}) {
    final file = name.replaceAllMapped(
      RegExp('[A-Z]'),
      (m) => '_${m[0]!.toLowerCase()}',
    );
    return 'assets/emojis/${dark ? 'dark' : 'light'}/$file.webp';
  }

  /// Dibujo de [emoji], o `null` si hay que mostrar el del teléfono.
  static HoymoniEmoji? of(String? emoji) =>
      emoji == null ? null : _byEmoji[_bare(emoji.trim())];

  /// Separa [text] en trozos de texto y dibujos, en orden.
  static List<({String text, HoymoniEmoji? drawing})> split(String text) {
    final parts = <({String text, HoymoniEmoji? drawing})>[];
    var start = 0;
    for (final m in _pattern.allMatches(text)) {
      if (m.start > start) {
        parts.add((text: text.substring(start, m.start), drawing: null));
      }
      parts.add((text: m[0]!, drawing: of(m[0])));
      start = m.end;
    }
    if (start < text.length) {
      parts.add((text: text.substring(start), drawing: null));
    }
    return parts;
  }

  /// "🍽️" se escribe a veces con un carácter invisible al final.
  static String _bare(String emoji) => emoji.replaceAll('\uFE0F', '');

  static final Map<String, HoymoniEmoji> _byEmoji = {
    for (final e in values)
      for (final text in [?e.emoji, ...e.also]) _bare(text): e,
  };

  /// No toma un trozo de un emoji compuesto (👨‍👩‍👧‍👦) ni uno con tono de
  /// piel: esos se ven completos, como los dibuja el teléfono.
  static final RegExp _pattern = () {
    final keys = _byEmoji.keys.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    return RegExp(
      '(?<!\\u200D)(?:${keys.map(RegExp.escape).join('|')})\\uFE0F?'
      r'(?![\u200D\uFE0F\u{1F3FB}-\u{1F3FF}])',
      unicode: true,
    );
  }();
}

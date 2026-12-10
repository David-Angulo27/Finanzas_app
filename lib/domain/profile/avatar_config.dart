/// Configuración del avatar 3D de Hoymoni (D65).
///
/// Solo se guarda qué personaje se eligió y sus tres colores, nunca el
/// modelo: los 4 modelos vienen con la app y se colorean al dibujarlos.
library;

/// Los cuatro personajes, cada uno con sus colores de fábrica.
enum AvatarStyle {
  maleStraight('male_straight', 'Chico liso', (1, 2, 0)),
  femaleStraight('female_straight', 'Chica lisa', (1, 1, 0)),
  maleCurly('male_curly', 'Chico crespo', (3, 0, 0)),
  femaleCurly('female_curly', 'Chica crespa', (3, 0, 0));

  const AvatarStyle(this.code, this.label, this.colors);

  /// Código estable que se guarda; no cambiarlo nunca.
  final String code;
  final String label;

  /// Piel, cabello y ojos con los que viene.
  final (int, int, int) colors;
}

final class AvatarConfig {
  const AvatarConfig({
    required this.style,
    required this.skinTone,
    required this.hairColor,
    required this.eyeColor,
  }) : assert(skinTone >= 0 && skinTone < options),
       assert(hairColor >= 0 && hairColor < options),
       assert(eyeColor >= 0 && eyeColor < options);

  /// El personaje con sus colores de fábrica.
  AvatarConfig.of(this.style)
    : skinTone = style.colors.$1,
      hairColor = style.colors.$2,
      eyeColor = style.colors.$3;

  /// Opciones de cada color (piel, cabello, ojos).
  static const options = 5;

  static const _prefix = 'avatar';
  static const _version = '2';

  /// Los avatares voxel de antes (D52) se guardaban así.
  static const _oldPrefix = 'voxel';
  static const _oldVersion = '1';

  /// Avatar de quien aún no elige.
  static final defaults = AvatarConfig.of(AvatarStyle.maleStraight);

  final AvatarStyle style;

  /// 0 = clara … 4 = oscura.
  final int skinTone;

  /// 0 = negro, castaño oscuro, castaño, rubio, 4 = pelirrojo.
  final int hairColor;

  /// 0 = café oscuro … 4 = azul.
  final int eyeColor;

  /// Clave que se guarda en el perfil: `avatar:2:male_curly:3:0:1`. Lleva
  /// versión para poder cambiar el formato sin romper perfiles guardados.
  String get key =>
      '$_prefix:$_version:${style.code}:$skinTone:$hairColor:$eyeColor';

  /// Lee una clave guardada. Un avatar de antes pasa al que más se le parece
  /// y uno desconocido, al de por defecto: nada guardado se rompe.
  static AvatarConfig parse(String? key) => tryParse(key) ?? defaults;

  /// Como [parse], pero `null` si la clave no es de ningún avatar.
  static AvatarConfig? tryParse(String? key) {
    final parts = key?.split(':');
    if (parts == null || parts.length != 6) return null;
    final [prefix, version, code, ...colors] = parts;
    final AvatarStyle? style;
    final bool old;
    if (prefix == _prefix && version == _version) {
      old = false;
      style = AvatarStyle.values.where((s) => s.code == code).firstOrNull;
    } else if (prefix == _oldPrefix && version == _oldVersion) {
      old = true;
      style = _oldStyles[code];
    } else {
      return null;
    }
    final numbers = [for (final c in colors) int.tryParse(c)];
    if (style == null ||
        numbers.any((n) => n == null || n < 0 || n >= options)) {
      return null;
    }
    return AvatarConfig(
      style: style,
      skinTone: numbers[0]!,
      hairColor: old ? _oldHair[numbers[1]!] : numbers[1]!,
      eyeColor: numbers[2]!,
    );
  }

  /// Peinados de antes: el "Moño" ya no existe y pasa a la chica crespa.
  static const _oldStyles = {
    'male_straight': AvatarStyle.maleStraight,
    'female_long': AvatarStyle.femaleStraight,
    'male_curly': AvatarStyle.maleCurly,
    'female_short': AvatarStyle.femaleCurly,
  };

  /// El castaño claro de antes no existe y el rubio cambió de lugar.
  static const _oldHair = [0, 1, 2, 2, 3];

  /// Otro personaje: conserva los colores que el usuario cambió; si siguen
  /// siendo los de fábrica, toma los del nuevo.
  AvatarConfig withStyle(AvatarStyle other) =>
      (skinTone, hairColor, eyeColor) == style.colors
      ? AvatarConfig.of(other)
      : copyWith(style: other);

  AvatarConfig copyWith({
    AvatarStyle? style,
    int? skinTone,
    int? hairColor,
    int? eyeColor,
  }) => AvatarConfig(
    style: style ?? this.style,
    skinTone: skinTone ?? this.skinTone,
    hairColor: hairColor ?? this.hairColor,
    eyeColor: eyeColor ?? this.eyeColor,
  );

  @override
  bool operator ==(Object other) =>
      other is AvatarConfig &&
      other.style == style &&
      other.skinTone == skinTone &&
      other.hairColor == hairColor &&
      other.eyeColor == eyeColor;

  @override
  int get hashCode => Object.hash(style, skinTone, hairColor, eyeColor);
}

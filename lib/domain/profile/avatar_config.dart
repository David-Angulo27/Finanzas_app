/// Configuración de un avatar voxel de Hoymoni (D52).
///
/// Solo se guarda esta configuración, nunca el modelo: el modelo se arma en
/// la app a partir de un cuerpo base (siempre con el buzo verde de Hoymoni)
/// más el peinado de [style], y se colorea con los índices de piel, cabello
/// y ojos. 4 peinados × 5 × 5 × 5 = 500 combinaciones sin un solo archivo.
library;

/// Peinado (y forma del avatar). El cuerpo y el rostro son los mismos.
enum AvatarStyle {
  maleCurly('male_curly', 'Crespo'),
  maleStraight('male_straight', 'Liso'),
  femaleLong('female_long', 'Largo'),
  femaleShort('female_short', 'Corto');

  const AvatarStyle(this.code, this.label);

  /// Código estable que se guarda; no cambiarlo nunca.
  final String code;
  final String label;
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

  /// Opciones de cada color (piel, cabello, ojos).
  static const options = 5;

  static const prefix = 'voxel:';
  static const _version = '1';

  /// Avatar de quien aún no elige.
  static const defaults = AvatarConfig(
    style: AvatarStyle.maleStraight,
    skinTone: 2,
    hairColor: 1,
    eyeColor: 1,
  );

  final AvatarStyle style;

  /// 0 = muy claro … 4 = oscuro.
  final int skinTone;

  /// 0 = negro … 4 = rubio.
  final int hairColor;

  /// 0 = marrón oscuro … 4 = azul.
  final int eyeColor;

  /// Clave que se guarda en el perfil: `voxel:1:male_curly:3:0:1`. Lleva
  /// versión para poder cambiar el formato sin romper perfiles guardados.
  String get key =>
      '$prefix$_version:${style.code}:$skinTone:$hairColor:$eyeColor';

  /// Lee una clave guardada. `null` si no es un avatar voxel válido (por
  /// ejemplo, un avatar emoji de antes): quien la muestra decide qué hacer.
  static AvatarConfig? tryParse(String? key) {
    if (key == null || !key.startsWith(prefix)) return null;
    final parts = key.substring(prefix.length).split(':');
    if (parts.length != 5 || parts[0] != _version) return null;
    final style = AvatarStyle.values
        .where((s) => s.code == parts[1])
        .firstOrNull;
    final numbers = [for (final p in parts.skip(2)) int.tryParse(p)];
    if (style == null ||
        numbers.any((n) => n == null || n < 0 || n >= options)) {
      return null;
    }
    return AvatarConfig(
      style: style,
      skinTone: numbers[0]!,
      hairColor: numbers[1]!,
      eyeColor: numbers[2]!,
    );
  }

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

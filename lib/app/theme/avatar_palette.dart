import 'package:material_ui/material_ui.dart';

import 'palette.dart';

/// Colores de los avatares voxel (D52). Viven en el tema como el resto de
/// colores de la app. Los nombres describen el tono, nunca personas.
abstract final class AvatarPalette {
  /// Piel: muy claro, claro, medio, moreno, oscuro.
  static const skin = [
    Color(0xFFF6D7C3),
    Color(0xFFE9BE9C),
    Color(0xFFC99470),
    Color(0xFF9C6644),
    Color(0xFF65402B),
  ];
  static const skinLabels = ['Muy claro', 'Claro', 'Medio', 'Moreno', 'Oscuro'];

  /// Cabello: negro, castaño muy oscuro, castaño, castaño claro, rubio.
  static const hair = [
    Color(0xFF221D1B),
    Color(0xFF3E2618),
    Color(0xFF6B4026),
    Color(0xFFA06C40),
    Color(0xFFDDB66A),
  ];
  static const hairLabels = [
    'Negro',
    'Castaño muy oscuro',
    'Castaño',
    'Castaño claro',
    'Rubio',
  ];

  /// Ojos: marrón oscuro, marrón, avellana, verde, azul.
  static const eyes = [
    Color(0xFF2E1C12),
    Color(0xFF5E3A20),
    Color(0xFF8A6A2C),
    Color(0xFF3C7A46),
    Color(0xFF3A6CA8),
  ];
  static const eyeLabels = [
    'Marrón oscuro',
    'Marrón',
    'Avellana',
    'Verde',
    'Azul',
  ];

  /// Buzo de Hoymoni: fijo, no se personaliza.
  static const hoodie = Color(0xFF3F9A2E);
  static const hoodieTrim = AppPalette.leaf;
  static const cord = Color(0xFFF4EFE4);

  static const eyeWhite = Color(0xFFFFFFFF);
  static const _mouthDark = Color(0xFF6E2C25);
  static const _mouthLight = Color(0xFFD98C80);

  /// Boca: oscura en piel clara, rosada en piel oscura (si no, no se ve).
  static Color mouthFor(Color skin) =>
      skin.computeLuminance() > 0.12 ? _mouthDark : _mouthLight;
  static const lash = Color(0xFF231A16);
  static const _blushTint = Color(0xFFE8735F);

  /// Rubor: la piel teñida de rosa, para que combine con cada tono.
  static Color blush(Color skin) => Color.lerp(skin, _blushTint, 0.35)!;

  /// Un tono más oscuro (mechones, cejas).
  static Color darker(Color c, double amount) =>
      Color.lerp(c, const Color(0xFF000000), amount)!;
}

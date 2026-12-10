import 'package:material_ui/material_ui.dart';

import '../../domain/profile/avatar_config.dart';

/// Colores de los avatares (D65), de la `paleta.json` que los acompaña. Cada
/// tono cambia varios materiales del modelo a la vez; la ropa, el blanco de
/// los ojos y la sonrisa no se personalizan.
abstract final class AvatarPalette {
  /// Piel, piel de lado y cuello.
  static const _skin = [
    [Color(0xFFF1C3A0), Color(0xFFCFA88A), Color(0xFFC19C80)],
    [Color(0xFFE9996A), Color(0xFFC8845B), Color(0xFFBA7A55)],
    [Color(0xFFC98054), Color(0xFFAD6E48), Color(0xFFA16643)],
    [Color(0xFFA65E36), Color(0xFF8F512E), Color(0xFF854B2B)],
    [Color(0xFF6B3D22), Color(0xFF5C341D), Color(0xFF56311B)],
  ];
  static const skinLabels = [
    'Clara',
    'Clara media',
    'Trigueña',
    'Morena',
    'Oscura',
  ];

  /// Pelo, pelo oscuro, pelo claro y cejas.
  static const _hair = [
    [
      Color(0xFF1E1612),
      Color(0xFF140F0C),
      Color(0xFF39322E),
      Color(0xFF130E0B),
    ],
    [
      Color(0xFF33241D),
      Color(0xFF231814),
      Color(0xFF4B3E38),
      Color(0xFF201612),
    ],
    [
      Color(0xFF5B3520),
      Color(0xFF3E2416),
      Color(0xFF724228),
      Color(0xFF382114),
    ],
    [
      Color(0xFFC79A52),
      Color(0xFF876938),
      Color(0xFFF9C066),
      Color(0xFF7B5F33),
    ],
    [
      Color(0xFF9A4320),
      Color(0xFF692E16),
      Color(0xFFC05428),
      Color(0xFF5F2A14),
    ],
  ];
  static const hairLabels = [
    'Negro',
    'Castaño oscuro',
    'Castaño',
    'Rubio',
    'Pelirrojo',
  ];

  static const eyes = [
    Color(0xFF2A1A12),
    Color(0xFF6B4226),
    Color(0xFF8F7236),
    Color(0xFF4C8A52),
    Color(0xFF4A80BF),
  ];
  static const eyeLabels = ['Café oscuro', 'Café', 'Avellana', 'Verde', 'Azul'];

  /// Muestras para elegir.
  static final skin = [for (final tone in _skin) tone.first];
  static final hair = [for (final tone in _hair) tone.first];

  /// Color elegido para un material del modelo, por su nombre; `null` si ese
  /// material no se personaliza.
  static Color? colorOf(String material, AvatarConfig config) {
    final skin = _skin[config.skinTone];
    final hair = _hair[config.hairColor];
    return switch (material) {
      'Piel' => skin[0],
      'PielLado' => skin[1],
      'Cuello' => skin[2],
      'Pelo' => hair[0],
      'PeloOscuro' => hair[1],
      'PeloClaro' => hair[2],
      'Cejas' => hair[3],
      'Ojos' => eyes[config.eyeColor],
      _ => null,
    };
  }
}

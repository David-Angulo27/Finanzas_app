import 'package:material_ui/material_ui.dart';

import 'palette.dart';

/// Violeta de la captura automática (D66): la bandeja "Movimientos
/// detectados" y todo lo suyo, para distinguirla del resto de la app.
///
/// Un movimiento confirmado deja de ser violeta, y los avisos de duplicado o
/// coincidencia usan el color de advertencia de siempre.
@immutable
final class CaptureColors extends ThemeExtension<CaptureColors> {
  const CaptureColors({
    required this.accent,
    required this.onAccent,
    required this.surface,
    required this.border,
    required this.textStrong,
    required this.textSoft,
  });

  /// Botón principal, ícono y contador.
  final Color accent;
  final Color onAccent;

  /// Fondo y borde (1,5 dp) del contenedor.
  final Color surface;
  final Color border;

  /// Títulos y textos secundarios sobre [surface].
  final Color textStrong;
  final Color textSoft;

  static const light = CaptureColors(
    accent: AppPalette.indigo,
    onAccent: AppPalette.white,
    surface: AppPalette.lilacMist,
    border: AppPalette.lilac,
    textStrong: AppPalette.indigoDeep,
    textSoft: AppPalette.indigo,
  );

  static const dark = CaptureColors(
    accent: AppPalette.lilac,
    onAccent: AppPalette.indigoNight,
    surface: AppPalette.indigoNight,
    border: AppPalette.indigo,
    textStrong: AppPalette.lilacMist,
    textSoft: AppPalette.lilacSoft,
  );

  static CaptureColors of(BuildContext context) =>
      Theme.of(context).extension<CaptureColors>()!;

  @override
  CaptureColors copyWith({
    Color? accent,
    Color? onAccent,
    Color? surface,
    Color? border,
    Color? textStrong,
    Color? textSoft,
  }) => CaptureColors(
    accent: accent ?? this.accent,
    onAccent: onAccent ?? this.onAccent,
    surface: surface ?? this.surface,
    border: border ?? this.border,
    textStrong: textStrong ?? this.textStrong,
    textSoft: textSoft ?? this.textSoft,
  );

  @override
  CaptureColors lerp(CaptureColors? other, double t) {
    if (other == null) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t)!;
    return CaptureColors(
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      surface: mix(surface, other.surface),
      border: mix(border, other.border),
      textStrong: mix(textStrong, other.textStrong),
      textSoft: mix(textSoft, other.textSoft),
    );
  }
}

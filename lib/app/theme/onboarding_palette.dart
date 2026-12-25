import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'palette.dart';

/// Colores del recorrido inicial (D65, D110): cada paso con su degradado vivo, que
/// se mezcla con el siguiente al deslizar. Son iguales en modo claro y
/// oscuro. Arriba, el tono brillante (tras el avatar); abajo, uno profundo,
/// para que el texto blanco se lea (4,5:1).
abstract final class OnboardingPalette {
  /// Índigo: "Entiende tu dinero" en el recorrido (D110) y la tarjeta de
  /// logros de Inicio (D111), donde el trofeo dorado resalta. Texto blanco
  /// con contraste de 4,5 o más.
  static const indigo = (Color(0xFF7C8CFF), Color(0xFF2F3A9E));

  static const pages = [
    (Color(0xFF4CD964), Color(0xFF0E6B34)), // verde
    // Lo que hace la app (D110), una pantalla por tema.
    (Color(0xFFFF8A65), Color(0xFFA3341C)), // coral: registrar sin escribir
    (Color(0xFFFF6FB5), Color(0xFF9E1A63)), // rosa: pagos
    indigo, // entender tu dinero
    (Color(0xFF38C6F4), Color(0xFF0B5E8A)), // celeste: más control
    (Color(0xFF5ED39A), Color(0xFF0F6A4B)), // esmeralda: a mano y seguro
    (Color(0xFFFFC93C), Color(0xFF9A5B00)), // dorado: logros
    (Color(0xFF3FB2FF), Color(0xFF0B4FB3)), // azul
    (Color(0xFFB57BFF), Color(0xFF5A21B6)), // violeta
    (Color(0xFF22D8C7), Color(0xFF066570)), // turquesa: monedas
    (Color(0xFFFFB238), Color(0xFFAD4508)), // naranja: cuentas
    (Color(0xFFAF9FFF), Color(0xFF443A9E)), // violeta de la captura (D66)
    (Color(0xFF8BE34A), Color(0xFF14602A)), // verde de la marca
  ];

  /// Textos, íconos y contornos sobre el fondo.
  static const on = AppPalette.white;

  /// Tarjetas translúcidas de los pasos de configuración (D95): fondo y
  /// borde sobre el degradado, y lo elegido, en blanco con texto oscuro.
  static const glass = Color(0x29FFFFFF);
  static const glassLine = Color(0x47FFFFFF);
  static const chosen = AppPalette.white;
  static const onChosen = AppPalette.ink;

  /// Resplandor y sombra del avatar.
  static const glow = Color(0x66FFFFFF);
  static const glowEnd = Color(0x00FFFFFF);
  static const shadow = Color(0x33000000);

  /// Hasta dónde llega el degradado: de ahí hacia abajo es un color plano.
  static const fade = 0.56;

  /// Los dos colores en [page], que puede ir entre dos pasos.
  static (Color, Color) at(double page) {
    final from = page.floor().clamp(0, pages.length - 1);
    final to = (from + 1).clamp(0, pages.length - 1);
    final t = (page - from).clamp(0.0, 1.0);
    final (a, b) = pages[from];
    final (c, d) = pages[to];
    return (_mix(a, c, t), _mix(b, d, t));
  }

  /// Pasa por los tonos intermedios (por el camino más corto) en vez de por
  /// el gris que da mezclar dos colores opuestos.
  static Color _mix(Color a, Color b, double t) {
    final x = HSVColor.fromColor(a), y = HSVColor.fromColor(b);
    var turn = (y.hue - x.hue) % 360;
    if (turn > 180) turn -= 360;
    return HSVColor.fromAHSV(
      1,
      (x.hue + turn * t) % 360,
      x.saturation + (y.saturation - x.saturation) * t,
      x.value + (y.value - x.value) * t,
    ).toColor();
  }

  /// El tema claro de la app con los botones en blanco.
  static final theme = () {
    final base = AppTheme.light();
    return base.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: AppPalette.white,
          foregroundColor: AppPalette.ink,
          disabledBackgroundColor: AppPalette.white.withValues(alpha: 0.5),
        ).merge(base.filledButtonTheme.style),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(foregroundColor: on)
            .merge(base.textButtonTheme.style),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: on,
          backgroundColor: Colors.transparent,
          side: const BorderSide(color: on, width: 1.4),
        ).merge(base.outlinedButtonTheme.style),
      ),
    );
  }();
}

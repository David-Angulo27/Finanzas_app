import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/institutions/institution.dart';
import 'palette.dart';

/// Degradado de un color de cuenta y el texto que va encima.
@immutable
final class LookStyle {
  const LookStyle(this.start, this.end, {this.on = AppPalette.white});

  final Color start;
  final Color end;
  final Color on;

  /// [on] al 80 % si aún se lee bien (4,5:1) en los dos extremos.
  Color get soft {
    bool readable(Color background) {
      final text = Color.alphaBlend(on.withValues(alpha: 0.8), background);
      return contrast(text, background) >= 4.5;
    }

    return readable(start) && readable(end) ? on.withValues(alpha: 0.8) : on;
  }

  /// Contraste WCAG entre dos colores opacos.
  static double contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05);
  }

  LinearGradient get gradient => LinearGradient(
    begin: Alignment.bottomLeft,
    end: Alignment.topRight,
    colors: [start, end],
  );
}

/// Colores propios de Hoymoni para cuentas y tarjetas (D63): ninguno es el
/// color exacto de una marca. El texto encima tiene al menos 4,5:1 en los dos
/// extremos (hay una prueba); seis tonos de la propuesta original no llegaban
/// y se oscurecieron.
abstract final class LookPalette {
  static LookStyle of(LookColor color) => switch (color) {
    LookColor.violeta => _violeta,
    LookColor.uva => _uva,
    LookColor.noche => _noche,
    LookColor.grafito => _grafito,
    LookColor.sol => _sol,
    LookColor.carmesi => _carmesi,
    LookColor.coral => _coral,
    LookColor.marino => _marino,
    LookColor.cielo => _cielo,
    LookColor.esmeralda => _esmeralda,
    LookColor.lima => _lima,
    LookColor.turquesa => _turquesa,
  };

  static const _violeta = LookStyle(Color(0xFF5B2A86), Color(0xFF8E4FC9));
  static const _uva = LookStyle(Color(0xFF3D1A5C), Color(0xFF6B3FA0));
  static const _noche = LookStyle(Color(0xFF1F2126), Color(0xFF3A3D45));
  static const _grafito = LookStyle(Color(0xFF4A4E57), Color(0xFF6E737D));
  static const _sol = LookStyle(
    Color(0xFFF2B705),
    Color(0xFFF7D154),
    on: Color(0xFF1F2126),
  );
  static const _carmesi = LookStyle(Color(0xFFA3162B), Color(0xFFCD4256));
  static const _coral = LookStyle(Color(0xFFA93F1F), Color(0xFFC74C28));
  static const _marino = LookStyle(Color(0xFF0B2E59), Color(0xFF1E5AA8));
  static const _cielo = LookStyle(Color(0xFF0F5597), Color(0xFF1572C9));
  static const _esmeralda = LookStyle(Color(0xFF0E6B47), Color(0xFF26845A));
  static const _lima = LookStyle(Color(0xFF35630A), Color(0xFF478310));
  static const _turquesa = LookStyle(Color(0xFF075961), Color(0xFF0A7C86));
}

/// Fondo con el degradado de un color. En modo oscuro lleva un borde fino:
/// los tonos como "Noche" se perderían contra el fondo.
BoxDecoration lookDecoration(
  BuildContext context,
  LookColor color, {
  required BorderRadius radius,
}) => BoxDecoration(
  gradient: LookPalette.of(color).gradient,
  borderRadius: radius,
  border: Theme.of(context).brightness == Brightness.dark
      ? Border.all(color: AppPalette.white.withValues(alpha: 0.16))
      : null,
);

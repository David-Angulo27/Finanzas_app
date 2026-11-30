import 'package:material_ui/material_ui.dart';

/// Paleta de identidad visual del usuario. Tiene prioridad sobre cualquier
/// paleta predeterminada de Material.
///
/// Colores base proporcionados: crema #F6F6C9, salvia #BAD1C2,
/// verde azulado #4FA095 y azul marino #153462.
///
/// PRELIMINAR: los tonos derivados (marcados "derivado") se calcularon a
/// partir de los 4 colores base mientras llega la imagen de referencia con la
/// escala completa. Al recibirla se reemplazan aquí, en un solo lugar.
///
/// Contraste medido (WCAG):
/// - navy sobre crema: 11,2:1 → texto y botones principales.
/// - blanco o navy sobre teal: 3,1:1 / 4,0:1 → NO sirve para texto normal;
///   el teal se usa en acentos, indicadores, gráficos y elementos grandes.
abstract final class AppPalette {
  // Base del usuario.
  static const cream = Color(0xFFF6F6C9);
  static const sage = Color(0xFFBAD1C2);
  static const teal = Color(0xFF4FA095);
  static const navy = Color(0xFF153462);

  // Derivados para modo claro.
  static const creamLight = Color(0xFFFCFCEA); // derivado
  static const creamDim = Color(0xFFEDEFC6); // derivado
  static const sageLight = Color(0xFFDCE8DD); // derivado
  static const tealDeep = Color(
    0xFF2F6E66,
  ); // derivado: teal con contraste 5,4:1 sobre crema
  static const navySoft = Color(
    0xFF3A5070,
  ); // derivado: texto secundario, 7,4:1 sobre crema

  // Derivados para modo oscuro (basados en el navy, no en colores invertidos).
  static const navyDeepest = Color(0xFF0A1830); // derivado
  static const navyDeep = Color(0xFF0E2140); // derivado: fondo modo oscuro
  static const navyRaised = Color(0xFF1B3D6E); // derivado
  static const navyMuted = Color(0xFF2A4A6E); // derivado: bordes

  // Estados (añadidos por necesidad, en tonos apagados compatibles).
  static const errorLight = Color(0xFFB4443C); // 4,9:1 sobre crema
  static const errorDark = Color(0xFFF0A39B);
  static const warningLight = Color(0xFF8A5A12);
  static const warningDark = Color(0xFFE8C07A);

  // Gráficos (Fase 8, derivados del teal y del rojo de estado). El teal de
  // marca es demasiado apagado para distinguir series: estos tonos pasan las
  // comprobaciones de luminosidad, croma, separación para daltonismo
  // (ΔE ≥ 10) y contraste ≥ 3:1 contra la superficie de cada modo (D43).
  static const chartIncomeLight = Color(0xFF008C7A); // derivado
  static const chartExpenseLight = Color(0xFFC9442E); // derivado
  static const chartIncomeDark = Color(0xFF1FB39E); // derivado
  static const chartExpenseDark = Color(0xFFF26F5E); // derivado
}

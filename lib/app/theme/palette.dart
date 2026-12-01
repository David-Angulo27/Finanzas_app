import 'package:material_ui/material_ui.dart';

/// Paleta de Hoymoni. Tiene prioridad sobre cualquier paleta predeterminada
/// de Material.
///
/// Sale de la imagen de referencia del usuario (diseño claro y oscuro,
/// D50), medida píxel a píxel: los colores marcados "ref" salen tal cual; los
/// "derivado" se ajustaron para cumplir el contraste WCAG donde el tono de
/// la imagen no alcanza (p. ej. el gris del texto secundario daba 2,3:1).
///
/// Contraste medido, modo claro (sobre fondo / tarjeta):
/// - [ink] 17,1 / 15,5 → texto.
/// - [inkSoft] 5,3 / 4,8 → texto secundario.
/// - [leaf] 6,9 / 6,3 → verde de marca: botones, pestaña activa, iconos.
/// - [income] ≥ 4,5 → ingresos.
/// - [stone] 3,8 / 3,5 → bordes de campos (mínimo 3:1).
/// Modo oscuro (sobre fondo / tarjeta): [chalk] 16,3 / 13,9; [chalkSoft]
/// 8,4 / 7,2; [neon] 13,4 / 11,4.
abstract final class AppPalette {
  // Modo claro: crema y beige.
  static const cream = Color(0xFFFEF7F2); // ref: fondo
  static const creamBright = Color(0xFFFFFBF8); // derivado
  static const sand = Color(0xFFF7ECDE); // ref: tarjetas
  static const sandNav = Color(0xFFF6EADB); // ref: barra de navegación
  static const sandDeep = Color(0xFFF3E5CD); // ref: botones de acción
  static const sandDeeper = Color(0xFFE9D9C0); // derivado
  static const sandLine = Color(0xFFE6D8C4); // derivado: divisores
  static const ink = Color(0xFF161614); // ref: texto
  static const inkSoft = Color(0xFF6E675E); // derivado: texto secundario
  static const stone = Color(0xFF857D71); // derivado: bordes

  // Verdes de la marca (claro).
  static const forest = Color(0xFF14561A); // ref: inicio del degradado
  static const leaf = Color(0xFF24631B); // ref: verde principal
  static const income = Color(0xFF2A6E22); // derivado: ingresos
  static const grass = Color(0xFF308729); // ref
  static const sprout = Color(0xFF58AF34); // ref
  static const lime = Color(0xFF82C13B); // ref: fin del degradado
  static const pistachio = Color(0xFFE3E9BD); // ref: pestaña activa
  static const pistachioDeep = Color(0xFFD5E2A4); // derivado: selección
  static const wheat = Color(0xFFE6EE99); // ref: tono más claro de la dona

  // Modo oscuro: casi negro con tarjetas grafito.
  static const night = Color(0xFF131413); // ref: fondo
  static const nightLowest = Color(0xFF0D0E0D); // derivado
  static const graphite = Color(0xFF242320); // ref: tarjetas
  static const nightNav = Color(0xFF1B1B18); // ref: barra de navegación
  static const moss = Color(0xFF2C3527); // ref: botones de acción
  static const mossHigh = Color(0xFF353D30); // derivado
  static const nightLine = Color(0xFF34332E); // derivado: divisores
  static const chalk = Color(0xFFF2F1EC); // derivado: texto
  static const chalkSoft = Color(0xFFB3AFA6); // derivado: texto secundario
  static const ash = Color(0xFF8A877E); // derivado: bordes

  // Verdes de la marca (oscuro).
  static const neon = Color(0xFF95F347); // ref: verde principal
  static const neonSoft = Color(0xFFB5EE7A); // derivado: texto en selección
  static const olive = Color(0xFF9CD142); // ref
  static const pine = Color(0xFF264519); // ref: pestaña activa
  static const deepPine = Color(0xFF073D0F); // ref: inicio del degradado
  static const meadow = Color(0xFF8FC43E); // ref: fin del degradado
  static const nightInk = Color(0xFF0E2A06); // derivado: texto sobre neón

  // Punto medio del degradado de la tarjeta del saldo (blanco encima ≥ 5,3:1).
  static const heroMidLight = Color(0xFF2E7A22); // derivado
  static const heroMidDark = Color(0xFF1F6A1C); // derivado

  // Estados (añadidos por necesidad, en tonos compatibles).
  static const errorLight = Color(0xFFB4443C); // 5,2:1 sobre cream
  static const errorDark = Color(0xFFF0A39B); // 9,2:1 sobre night
  static const warningLight = Color(0xFF8A5A12); // 5,6:1 sobre cream
  static const warningDark = Color(0xFFE8C07A); // 10,8:1 sobre night

  static const white = Color(0xFFFFFFFF);

  // "G" de Google, solo en "Continuar con Google" (colores de su marca).
  static const googleBlue = Color(0xFF4285F4);
  static const googleGreen = Color(0xFF34A853);
  static const googleYellow = Color(0xFFFBBC05);
  static const googleRed = Color(0xFFEA4335);

  // Gráficos (D43): verde azulado y rojo, porque verde contra rojo no se
  // distingue con daltonismo (ΔE 3,5). Validados contra las tarjetas de
  // Hoymoni: luminosidad, croma, separación para daltonismo y contraste.
  static const chartIncomeLight = Color(0xFF008C7A); // derivado
  static const chartExpenseLight = Color(0xFFC9442E); // derivado
  static const chartIncomeDark = Color(0xFF1FB39E); // derivado
  static const chartExpenseDark = Color(0xFFF26F5E); // derivado

  // Dona de gastos: un solo tono verde, de mayor a menor (validado como
  // escala ordinal: luminosidad monótona y el tono más suave ≥ 2:1).
  static const donutLight = [
    Color(0xFF14561A),
    Color(0xFF2E7D2A),
    Color(0xFF4E9B33),
    Color(0xFF79B544),
  ];
  static const donutDark = [
    Color(0xFFB2E44E),
    Color(0xFF8ACB45),
    Color(0xFF5FA83A),
    Color(0xFF3E8A2A),
  ];
}

import 'package:material_ui/material_ui.dart';

/// Paleta de identidad visual del usuario. Tiene prioridad sobre cualquier
/// paleta predeterminada de Material.
///
/// Decisión del usuario (Fase 10, D47): la base son los verdes de su imagen
/// de referencia (salvia, menta y oliva) para fondos, tarjetas y acentos, y
/// el azul marino #153462 para el texto y los elementos importantes, porque
/// los verdes solos no dan contraste suficiente para leer.
///
/// Escala de la imagen, medida píxel a píxel (fila por fila, de oscuro a
/// claro): los colores marcados "imagen" salen tal cual; los "derivado" se
/// calcularon a partir de ellos para cubrir lo que la imagen no trae (texto,
/// modo oscuro, estados).
///
/// Contraste medido (WCAG), modo claro sobre el fondo [mist]:
/// - [navy] 11,3:1 → texto y botones principales.
/// - [olive] 7,8:1 → texto secundario.
/// - [forest] 5,8:1 → ingresos y acentos verdes con texto.
/// - [oliveMid] 4,0:1 → bordes de campos (mínimo 3:1 para controles).
/// - [green], [mint]: menos de 4,5:1 → solo rellenos y elementos grandes.
/// Modo oscuro sobre [nightSurface]: [mist] 15,9:1, [sageGray] 10,1:1,
/// [mintLight] 10,1:1.
abstract final class AppPalette {
  // Fila 1 de la imagen: verdes muy claros (fondos).
  static const sageGray = Color(0xFFBFCAA8); // imagen
  static const pale = Color(0xFFD9E1C8); // imagen
  static const mist = Color(0xFFF3F7E8); // imagen: fondo del modo claro

  // Fila 2: verde y menta (acentos).
  static const green = Color(0xFF5C8972); // imagen
  static const mint = Color(0xFF74AF93); // imagen
  static const mintLight = Color(0xFF8FD4AF); // imagen: resaltar (claro)

  // Fila 3: verde azulado apagado.
  static const tealSage = Color(0xFF56776C); // imagen
  static const tealSageMid = Color(0xFF7EA296); // imagen
  static const tealSageLight = Color(0xFFA6CCBD); // imagen

  // Fila 4: oliva grisáceo (textos secundarios, bordes).
  static const olive = Color(0xFF474F44); // imagen: texto secundario
  static const oliveMid = Color(0xFF707C68); // imagen: bordes
  static const oliveLight = Color(0xFF9CA88F); // imagen

  // Azul marino del usuario: texto y lo importante.
  static const navy = Color(0xFF153462);

  // Derivados para el modo claro.
  static const paper = Color(0xFFFBFDF6); // derivado: tarjetas
  static const meadow = Color(0xFFE4EBD5); // derivado: barra de navegación
  static const forest = Color(
    0xFF2F6A52,
  ); // derivado: verde de la imagen oscurecido para texto (5,8:1)

  // Derivados para el modo oscuro: verde oliva muy oscuro (no invertido).
  static const nightLowest = Color(0xFF101511); // derivado
  static const nightSurface = Color(0xFF161C17); // derivado: fondo
  static const nightCard = Color(0xFF1D241E); // derivado: tarjetas
  static const nightContainer = Color(0xFF232B24); // derivado: navegación
  static const nightHigh = Color(0xFF2B342C); // derivado
  static const nightHighest = Color(0xFF344036); // derivado
  static const nightOutline = Color(0xFF3A453B); // derivado: divisores
  static const nightForest = Color(0xFF2F5A4A); // derivado: resaltar
  static const nightInk = Color(0xFF0F1D16); // derivado: texto sobre menta

  // Estados (añadidos por necesidad, en tonos apagados compatibles).
  static const errorLight = Color(0xFFB4443C); // 5,0:1 sobre mist
  static const errorDark = Color(0xFFF0A39B); // 8,6:1 sobre nightSurface
  static const warningLight = Color(0xFF8A5A12); // 5,4:1 sobre mist
  static const warningDark = Color(0xFFE8C07A); // 10,1:1 sobre nightSurface

  // Gráficos (D43): pasan las comprobaciones de luminosidad, croma,
  // separación para daltonismo (ΔE ≥ 10) y contraste ≥ 3:1 también contra
  // las superficies verdes de la Fase 10.
  static const chartIncomeLight = Color(0xFF008C7A); // derivado
  static const chartExpenseLight = Color(0xFFC9442E); // derivado
  static const chartIncomeDark = Color(0xFF1FB39E); // derivado
  static const chartExpenseDark = Color(0xFFF26F5E); // derivado
}

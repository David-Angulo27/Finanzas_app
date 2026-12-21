import 'package:material_ui/material_ui.dart';

import 'palette.dart';

/// Colores de la imagen "Resumen Hoymoni" (D88). Son siempre los del modo
/// claro, para que quien la recibe la vea igual, y los de la marca: el
/// degradado verde del logo, no los de ningún banco ni billetera.
abstract final class ShareCardPalette {
  static const headerStart = AppPalette.forest;
  static const headerEnd = AppPalette.grass;
  static const onHeader = AppPalette.white;
  static const onHeaderSoft = Color(0xD9FFFFFF);

  /// Fondo del logo, para que se vea sobre el verde.
  static const logoBack = AppPalette.white;

  static const paper = AppPalette.paper;
  static const ink = AppPalette.ink;
  static const inkSoft = AppPalette.inkSoft;
  static const line = AppPalette.mistLine;
  static const footer = AppPalette.mist;

  /// El valor principal (monto, total o saldo).
  static const highlight = AppPalette.leaf;
}

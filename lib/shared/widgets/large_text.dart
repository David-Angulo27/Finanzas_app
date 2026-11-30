import 'package:material_ui/material_ui.dart';

/// Accesibilidad: con la letra del sistema muy grande, lo que va al lado del
/// texto (importes) ya no cabe y pasa a la línea de abajo. Se reacomoda en
/// vez de achicar la letra, que es justo lo que la persona pidió agrandar.
extension LargeText on BuildContext {
  /// La letra está al 150 % o más.
  bool get largeText => MediaQuery.textScalerOf(this).scale(10) >= 15;
}

/// Reparte el subtítulo y el importe de una fila de lista: el importe va a la
/// derecha ([trailing]) o, con la letra muy grande, debajo del subtítulo.
({Widget? subtitle, Widget? trailing}) amountSlots(
  BuildContext context, {
  required Widget amount,
  Widget? subtitle,
}) {
  if (!context.largeText) return (subtitle: subtitle, trailing: amount);
  return (
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [?subtitle, const SizedBox(height: 4), amount],
    ),
    trailing: null,
  );
}

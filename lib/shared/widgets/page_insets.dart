import 'package:material_ui/material_ui.dart';

/// Margen de una lista que pasa por debajo de la isla de navegación: al
/// final deja libre el alto de la isla, para que nada quede tapado.
EdgeInsets pageInsets(BuildContext context, EdgeInsets base) =>
    base.copyWith(bottom: base.bottom + MediaQuery.paddingOf(context).bottom);

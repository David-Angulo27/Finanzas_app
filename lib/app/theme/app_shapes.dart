import 'package:material_ui/material_ui.dart';

/// Esquinas de la app (D62): suaves y consistentes. Los botones, chips y el
/// buscador son pastillas (`StadiumBorder`).
abstract final class AppRadii {
  /// Muestras, barras y marcas pequeñas.
  static const small = 10.0;

  /// Campos, menús y botones de acción.
  static const field = 18.0;

  /// Tarjetas.
  static const card = 24.0;

  /// Diálogos, hojas y la tarjeta del saldo.
  static const sheet = 30.0;

  /// Isla de navegación y buscador.
  static const pill = 32.0;
}

/// Duraciones y curvas comunes (D62): entre 250 y 350 ms, desacelerando.
abstract final class AppMotion {
  static const duration = Duration(milliseconds: 300);
  static const exit = Duration(milliseconds: 240);
  static const curve = Curves.easeOutCubic;
  static const exitCurve = Curves.easeInCubic;

  static const style = AnimationStyle(
    duration: duration,
    reverseDuration: exit,
    curve: curve,
    reverseCurve: exitCurve,
  );
}

/// Sombra suave de lo que flota (isla, menús).
List<BoxShadow> softShadow(BuildContext context) => [
  BoxShadow(
    color: Theme.of(context).colorScheme.shadow.withValues(
      alpha: Theme.of(context).brightness == Brightness.dark ? 0.45 : 0.10,
    ),
    blurRadius: 28,
    offset: const Offset(0, 8),
  ),
];

/// Contorno de los campos: fondo redondeado sin línea, y un borde redondeado
/// solo con el foco o un error. La etiqueta queda DENTRO del campo (por eso
/// no es un `OutlineInputBorder`, que la pondría cortando el borde).
class SoftInputBorder extends UnderlineInputBorder {
  const SoftInputBorder({
    super.borderSide = BorderSide.none,
    super.borderRadius = const BorderRadius.all(
      Radius.circular(AppRadii.field),
    ),
  });

  /// Pastilla (buscador).
  static const pill = SoftInputBorder(
    borderRadius: BorderRadius.all(Radius.circular(AppRadii.pill)),
  );

  @override
  SoftInputBorder copyWith({
    BorderSide? borderSide,
    BorderRadius? borderRadius,
  }) => SoftInputBorder(
    borderSide: borderSide ?? this.borderSide,
    borderRadius: borderRadius ?? this.borderRadius,
  );

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  SoftInputBorder scale(double t) => SoftInputBorder(
    borderSide: borderSide.scale(t),
    borderRadius: borderRadius,
  );

  @override
  void paint(
    Canvas canvas,
    Rect rect, {
    double? gapStart,
    double gapExtent = 0.0,
    double gapPercentage = 0.0,
    TextDirection? textDirection,
  }) {
    if (borderSide.style == BorderStyle.none || borderSide.width == 0) return;
    canvas.drawRRect(
      borderRadius.toRRect(rect).deflate(borderSide.width / 2),
      borderSide.toPaint(),
    );
  }

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is SoftInputBorder
      ? SoftInputBorder(
          borderSide: BorderSide.lerp(a.borderSide, borderSide, t),
          borderRadius: BorderRadius.lerp(a.borderRadius, borderRadius, t)!,
        )
      : super.lerpFrom(a, t);

  @override
  ShapeBorder? lerpTo(ShapeBorder? b, double t) => b is SoftInputBorder
      ? SoftInputBorder(
          borderSide: BorderSide.lerp(borderSide, b.borderSide, t),
          borderRadius: BorderRadius.lerp(borderRadius, b.borderRadius, t)!,
        )
      : super.lerpTo(b, t);
}

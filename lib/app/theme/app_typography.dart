import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

/// Tipografía de toda la app (D80): Plus Jakarta Sans, incluida en la app
/// (`assets/fonts/`). No se descarga nada: funciona sin internet y sin
/// avisarle a ningún servidor.
abstract final class AppTypography {
  static const family = 'PlusJakartaSans';

  /// Todos los números del mismo ancho, para que las cifras queden en columna.
  static const tabular = [FontFeature.tabularFigures()];

  /// Título de las cinco pestañas ("Informes") y de las demás pantallas.
  static const largeTitle = 26.0;
  static const pageTitle = 22.0;

  /// Los tamaños y grosores de la app sobre los estilos de Material.
  /// [soft]: gris medio de los textos secundarios.
  static TextTheme apply(TextTheme base, {required Color soft}) {
    TextStyle? heading(TextStyle? s, double spacing) =>
        s?.copyWith(fontWeight: FontWeight.w800, letterSpacing: spacing);
    TextStyle? body(TextStyle? s, {Color? color}) => s?.copyWith(
      fontWeight: FontWeight.w500,
      letterSpacing: 0,
      color: color,
    );
    TextStyle? label(TextStyle? s) =>
        s?.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0);

    return base.copyWith(
      displayLarge: heading(base.displayLarge, -1),
      displayMedium: heading(base.displayMedium, -1),
      displaySmall: heading(base.displaySmall, -1),
      headlineLarge: heading(base.headlineLarge, -1),
      headlineMedium: heading(base.headlineMedium, -0.8),
      headlineSmall: heading(base.headlineSmall, -0.7),
      titleLarge: heading(base.titleLarge, -0.6),
      titleMedium: heading(base.titleMedium, -0.4),
      titleSmall: base.titleSmall?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
      bodyLarge: body(base.bodyLarge),
      bodyMedium: body(base.bodyMedium),
      bodySmall: body(base.bodySmall, color: soft),
      labelLarge: label(base.labelLarge),
      labelMedium: label(base.labelMedium),
      labelSmall: label(base.labelSmall),
    );
  }

  /// Título de una sección grande ("Por categoría", "Mis finanzas").
  static TextStyle? sectionTitle(BuildContext context) =>
      Theme.of(context).textTheme.titleMedium
          ?.copyWith(fontSize: 19, letterSpacing: -0.6);

  /// La licencia de la fuente (SIL Open Font License) en la lista de
  /// licencias de la app.
  static void registerLicense() => LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(const [
      'Plus Jakarta Sans',
    ], await rootBundle.loadString('assets/fonts/PlusJakartaSans-OFL.txt'));
  });
}

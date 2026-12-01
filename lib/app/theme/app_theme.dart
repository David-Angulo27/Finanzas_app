import 'package:material_ui/material_ui.dart';

import 'finance_colors.dart';
import 'palette.dart';

/// Temas claro y oscuro de Hoymoni, construidos a mano a partir de
/// [AppPalette] (D50).
///
/// No se usa `ColorScheme.fromSeed` a propósito: generaría tonos propios de
/// Material y la identidad cromática del usuario se perdería.
abstract final class AppTheme {
  /// Modo claro de Hoymoni: fondo crema, tarjetas beige y verde hoja.
  ///
  /// Cada tema se construye una sola vez: dos `ThemeData` armados por separado
  /// no son iguales (`==`), y `MaterialApp` animaría un cambio de tema
  /// —reconstruyendo toda la app en cada cuadro— cada vez que cambia el perfil.
  static ThemeData light() => _light;

  /// Modo oscuro de Hoymoni: casi negro, tarjetas grafito y verde neón
  /// (definido aparte, no invertido). Las tarjetas ([surfaceContainerLow])
  /// van un poco más claras que la barra de navegación, como en la
  /// referencia.
  static ThemeData dark() => _dark;

  static final _light = _build(
    const ColorScheme(
      brightness: Brightness.light,
      primary: AppPalette.leaf,
      onPrimary: AppPalette.white,
      primaryContainer: AppPalette.pistachio,
      onPrimaryContainer: AppPalette.forest,
      secondary: AppPalette.forest,
      onSecondary: AppPalette.white,
      secondaryContainer: AppPalette.sandDeep,
      onSecondaryContainer: AppPalette.forest,
      tertiary: AppPalette.income,
      onTertiary: AppPalette.white,
      error: AppPalette.errorLight,
      onError: AppPalette.white,
      surface: AppPalette.cream,
      onSurface: AppPalette.ink,
      onSurfaceVariant: AppPalette.inkSoft,
      surfaceContainerLowest: AppPalette.creamBright,
      surfaceContainerLow: AppPalette.sand,
      surfaceContainer: AppPalette.sandNav,
      surfaceContainerHigh: AppPalette.sandDeep,
      surfaceContainerHighest: AppPalette.sandDeeper,
      outline: AppPalette.stone,
      outlineVariant: AppPalette.sandLine,
    ),
    FinanceColors.light,
  );

  static final _dark = _build(
    const ColorScheme(
      brightness: Brightness.dark,
      primary: AppPalette.neon,
      onPrimary: AppPalette.nightInk,
      primaryContainer: AppPalette.pine,
      onPrimaryContainer: AppPalette.neonSoft,
      secondary: AppPalette.olive,
      onSecondary: AppPalette.nightInk,
      secondaryContainer: AppPalette.moss,
      onSecondaryContainer: AppPalette.neon,
      tertiary: AppPalette.meadow,
      onTertiary: AppPalette.nightInk,
      error: AppPalette.errorDark,
      onError: AppPalette.nightInk,
      surface: AppPalette.night,
      onSurface: AppPalette.chalk,
      onSurfaceVariant: AppPalette.chalkSoft,
      surfaceContainerLowest: AppPalette.nightLowest,
      surfaceContainerLow: AppPalette.graphite,
      surfaceContainer: AppPalette.nightNav,
      surfaceContainerHigh: AppPalette.moss,
      surfaceContainerHighest: AppPalette.mossHigh,
      outline: AppPalette.ash,
      outlineVariant: AppPalette.nightLine,
    ),
    FinanceColors.dark,
  );

  static ThemeData _build(
    ColorScheme scheme,
    FinanceColors finance,
  ) => ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: scheme.surface,
    extensions: [finance],
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 1,
    ),
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      // Como en la referencia: tarjetas rellenas, sin borde.
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainer,
      indicatorColor: scheme.primaryContainer,
      indicatorShape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      iconTheme: WidgetStateProperty.resolveWith(
        (states) => IconThemeData(
          color: states.contains(WidgetState.selected)
              ? scheme.onPrimaryContainer
              : scheme.onSurfaceVariant,
        ),
      ),
      labelTextStyle: WidgetStateProperty.resolveWith(
        (states) => TextStyle(
          fontSize: 12,
          fontWeight: states.contains(WidgetState.selected)
              ? FontWeight.w600
              : FontWeight.w500,
          color: states.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.onSurfaceVariant,
        ),
      ),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: scheme.primary,
      foregroundColor: scheme.onPrimary,
    ),
    // El fondo de las barras debe verse vacío: con el color por defecto
    // de Material una barra en 0 % parecía llena.
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: scheme.surfaceContainerHighest,
      circularTrackColor: Colors.transparent,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      dragHandleColor: scheme.onSurfaceVariant,
    ),
  );
}

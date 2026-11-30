import 'package:material_ui/material_ui.dart';

import 'finance_colors.dart';
import 'palette.dart';

/// Temas claro y oscuro construidos a mano a partir de [AppPalette].
///
/// No se usa `ColorScheme.fromSeed` a propósito: generaría tonos propios de
/// Material y la identidad cromática del usuario se perdería.
abstract final class AppTheme {
  static ThemeData light() => _build(
    const ColorScheme(
      brightness: Brightness.light,
      primary: AppPalette.navy,
      onPrimary: AppPalette.mist,
      primaryContainer: AppPalette.mintLight,
      onPrimaryContainer: AppPalette.navy,
      secondary: AppPalette.forest,
      onSecondary: AppPalette.mist,
      secondaryContainer: AppPalette.tealSageLight,
      onSecondaryContainer: AppPalette.navy,
      tertiary: AppPalette.green,
      onTertiary: AppPalette.mist,
      error: AppPalette.errorLight,
      onError: AppPalette.paper,
      surface: AppPalette.mist,
      onSurface: AppPalette.navy,
      onSurfaceVariant: AppPalette.olive,
      surfaceContainerLowest: AppPalette.paper,
      surfaceContainerLow: AppPalette.paper,
      surfaceContainer: AppPalette.meadow,
      surfaceContainerHigh: AppPalette.pale,
      surfaceContainerHighest: AppPalette.sageGray,
      outline: AppPalette.oliveMid,
      outlineVariant: AppPalette.sageGray,
    ),
    FinanceColors.light,
  );

  /// Modo oscuro con los tonos más oscuros de la paleta (verde oliva), no
  /// los colores invertidos. El azul marino se conserva en los elementos
  /// seleccionados para que la identidad siga siendo reconocible.
  static ThemeData dark() => _build(
    const ColorScheme(
      brightness: Brightness.dark,
      primary: AppPalette.mintLight,
      onPrimary: AppPalette.nightInk,
      primaryContainer: AppPalette.nightForest,
      onPrimaryContainer: AppPalette.mist,
      secondary: AppPalette.tealSageLight,
      onSecondary: AppPalette.nightInk,
      secondaryContainer: AppPalette.navy,
      onSecondaryContainer: AppPalette.mist,
      tertiary: AppPalette.mint,
      onTertiary: AppPalette.nightInk,
      error: AppPalette.errorDark,
      onError: AppPalette.nightInk,
      surface: AppPalette.nightSurface,
      onSurface: AppPalette.mist,
      onSurfaceVariant: AppPalette.sageGray,
      surfaceContainerLowest: AppPalette.nightLowest,
      surfaceContainerLow: AppPalette.nightCard,
      surfaceContainer: AppPalette.nightContainer,
      surfaceContainerHigh: AppPalette.nightHigh,
      surfaceContainerHighest: AppPalette.nightHighest,
      outline: AppPalette.oliveMid,
      outlineVariant: AppPalette.nightOutline,
    ),
    FinanceColors.dark,
  );

  static ThemeData _build(ColorScheme scheme, FinanceColors finance) =>
      ThemeData(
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
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: scheme.outlineVariant),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
        ),
        navigationBarTheme: NavigationBarThemeData(
          backgroundColor: scheme.surfaceContainer,
          indicatorColor: scheme.primaryContainer,
        ),
        // El fondo de las barras debe verse vacío: con el color por defecto
        // de Material una barra en 0 % parecía llena.
        progressIndicatorTheme: ProgressIndicatorThemeData(
          linearTrackColor: scheme.surfaceContainerHighest,
          circularTrackColor: Colors.transparent,
        ),
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        bottomSheetTheme: BottomSheetThemeData(
          showDragHandle: true,
          dragHandleColor: scheme.onSurfaceVariant,
        ),
      );
}

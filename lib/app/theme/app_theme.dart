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
      onPrimary: AppPalette.cream,
      primaryContainer: AppPalette.sage,
      onPrimaryContainer: AppPalette.navy,
      secondary: AppPalette.tealDeep,
      onSecondary: AppPalette.cream,
      secondaryContainer: AppPalette.sageLight,
      onSecondaryContainer: AppPalette.navy,
      tertiary: AppPalette.teal,
      onTertiary: AppPalette.navy,
      error: AppPalette.errorLight,
      onError: Colors.white,
      surface: AppPalette.cream,
      onSurface: AppPalette.navy,
      onSurfaceVariant: AppPalette.navySoft,
      surfaceContainerLowest: AppPalette.creamLight,
      surfaceContainerLow: AppPalette.creamLight,
      surfaceContainer: AppPalette.creamDim,
      surfaceContainerHigh: AppPalette.sageLight,
      surfaceContainerHighest: AppPalette.sage,
      outline: AppPalette.navySoft,
      outlineVariant: AppPalette.sage,
    ),
    FinanceColors.light,
  );

  static ThemeData dark() => _build(
    const ColorScheme(
      brightness: Brightness.dark,
      primary: AppPalette.teal,
      onPrimary: AppPalette.navyDeepest,
      primaryContainer: AppPalette.navy,
      onPrimaryContainer: AppPalette.cream,
      secondary: AppPalette.sage,
      onSecondary: AppPalette.navyDeepest,
      secondaryContainer: AppPalette.navyRaised,
      onSecondaryContainer: AppPalette.cream,
      tertiary: AppPalette.cream,
      onTertiary: AppPalette.navyDeepest,
      error: AppPalette.errorDark,
      onError: AppPalette.navyDeepest,
      surface: AppPalette.navyDeep,
      onSurface: AppPalette.cream,
      onSurfaceVariant: AppPalette.sage,
      surfaceContainerLowest: AppPalette.navyDeepest,
      surfaceContainerLow: AppPalette.navyDeep,
      surfaceContainer: AppPalette.navy,
      surfaceContainerHigh: AppPalette.navy,
      surfaceContainerHighest: AppPalette.navyRaised,
      outline: AppPalette.sage,
      outlineVariant: AppPalette.navyMuted,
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
      );
}

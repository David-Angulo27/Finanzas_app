import 'package:material_ui/material_ui.dart';

import 'app_shapes.dart';
import 'app_typography.dart';
import 'capture_colors.dart';
import 'finance_colors.dart';
import 'palette.dart';
import 'soft_transitions.dart';

/// Temas claro y oscuro de Hoymoni, construidos a mano a partir de
/// [AppPalette] (D50).
///
/// No se usa `ColorScheme.fromSeed` a propósito: generaría tonos propios de
/// Material y la identidad cromática del usuario se perdería.
abstract final class AppTheme {
  /// Modo claro de Hoymoni: fondo blanco, tarjetas gris claro y verde hoja
  /// (D62).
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
      secondaryContainer: AppPalette.mistDeep,
      onSecondaryContainer: AppPalette.forest,
      tertiary: AppPalette.income,
      onTertiary: AppPalette.white,
      error: AppPalette.errorLight,
      onError: AppPalette.white,
      surface: AppPalette.paper,
      onSurface: AppPalette.ink,
      onSurfaceVariant: AppPalette.inkSoft,
      surfaceContainerLowest: AppPalette.paper,
      surfaceContainerLow: AppPalette.mist,
      surfaceContainer: AppPalette.mistDeep,
      surfaceContainerHigh: AppPalette.mistDeep,
      surfaceContainerHighest: AppPalette.mistDeeper,
      outline: AppPalette.steel,
      outlineVariant: AppPalette.mistLine,
    ),
    FinanceColors.light,
    CaptureColors.light,
    AppPalette.veilLight,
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
    CaptureColors.dark,
    AppPalette.veilDark,
  );

  /// [veil]: gris translúcido de chips, buscador y campos.
  static ThemeData _build(
    ColorScheme scheme,
    FinanceColors finance,
    CaptureColors capture,
    Color veil,
  ) {
    final dark = scheme.brightness == Brightness.dark;
    // Lo que flota sobre el contenido: blanco en claro; en oscuro, los tonos
    // que ya usaba cada pieza.
    final sheet = dark ? scheme.surfaceContainerLow : scheme.surface;
    final dialog = dark ? scheme.surfaceContainerHigh : scheme.surface;
    final menu = dark ? scheme.surfaceContainer : scheme.surface;
    final shadow = scheme.shadow.withValues(alpha: dark ? 0.5 : 0.18);
    final hairline = scheme.outlineVariant;
    RoundedRectangleBorder rounded(double radius) =>
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius));
    // Elegido = verde claro de la marca; lo demás, gris translúcido.
    Color choice(Set<WidgetState> states) =>
        states.contains(WidgetState.selected) ? scheme.primaryContainer : veil;
    Color onChoice(Set<WidgetState> states) =>
        states.contains(WidgetState.selected)
        ? scheme.onPrimaryContainer
        : states.contains(WidgetState.disabled)
        ? scheme.onSurface.withValues(alpha: 0.38)
        : scheme.onSurface;
    final choiceColor = WidgetStateProperty.resolveWith(choice);
    final onChoiceColor = WidgetStateColor.resolveWith(onChoice);
    ButtonStyle press([ButtonStyle? style]) =>
        (style ?? const ButtonStyle()).copyWith(
          foregroundBuilder: _pressScale,
          animationDuration: const Duration(milliseconds: 160),
        );

    final base = ThemeData(
      colorScheme: scheme,
      fontFamily: AppTypography.family,
      scaffoldBackgroundColor: scheme.surface,
      extensions: [finance, capture],
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: SoftPageTransitionsBuilder(),
          TargetPlatform.iOS: SoftPageTransitionsBuilder(),
        },
      ),
      // Al tocar: un velo suave en vez de la onda de Material.
      splashFactory: NoSplash.splashFactory,
      highlightColor: scheme.onSurface.withValues(alpha: dark ? 0.08 : 0.06),
      dividerTheme: DividerThemeData(color: hairline, thickness: 0.7),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        clipBehavior: Clip.antiAlias,
        shape: rounded(AppRadii.card),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: veil,
        contentPadding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        border: const SoftInputBorder(),
        enabledBorder: const SoftInputBorder(),
        disabledBorder: const SoftInputBorder(),
        focusedBorder: SoftInputBorder(
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: SoftInputBorder(
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: SoftInputBorder(
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: choiceColor,
          foregroundColor: onChoiceColor,
          side: const WidgetStatePropertyAll(BorderSide.none),
          shape: const WidgetStatePropertyAll(StadiumBorder()),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(style: press()),
      textButtonTheme: TextButtonThemeData(style: press()),
      elevatedButtonTheme: ElevatedButtonThemeData(style: press()),
      // Secundarios: pastilla gris translúcida, sin borde.
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: press(
          OutlinedButton.styleFrom(
            backgroundColor: veil,
            side: BorderSide.none,
          ),
        ),
      ),
      iconButtonTheme: const IconButtonThemeData(
        style: ButtonStyle(foregroundBuilder: _pressScale),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 3,
        highlightElevation: 1,
        shape: const StadiumBorder(),
      ),
      // El fondo de las barras debe verse vacío: con el color por defecto
      // de Material una barra en 0 % parecía llena.
      progressIndicatorTheme: ProgressIndicatorThemeData(
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: Colors.transparent,
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: rounded(AppRadii.field),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: dialog,
        surfaceTintColor: Colors.transparent,
        shape: rounded(AppRadii.sheet),
      ),
      datePickerTheme: DatePickerThemeData(
        backgroundColor: dialog,
        surfaceTintColor: Colors.transparent,
        shape: rounded(AppRadii.sheet),
        headerBackgroundColor: dialog,
        headerForegroundColor: scheme.onSurface,
        dividerColor: hairline,
        rangePickerBackgroundColor: sheet,
        rangePickerSurfaceTintColor: Colors.transparent,
        rangePickerHeaderBackgroundColor: sheet,
        rangePickerHeaderForegroundColor: scheme.onSurface,
        rangeSelectionBackgroundColor: scheme.primaryContainer,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: menu,
        surfaceTintColor: Colors.transparent,
        elevation: 10,
        shadowColor: shadow,
        shape: rounded(AppRadii.field),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: sheet,
        modalBackgroundColor: sheet,
        surfaceTintColor: Colors.transparent,
        showDragHandle: true,
        dragHandleColor: scheme.outline,
        dragHandleSize: const Size(36, 5),
        clipBehavior: Clip.antiAlias,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadii.sheet),
          ),
        ),
      ),
    );
    // Sobre el tema ya armado, para partir de los estilos con su color.
    final text = AppTypography.apply(
      base.textTheme,
      soft: scheme.onSurfaceVariant,
    );
    final theme = base.copyWith(textTheme: text);
    return theme.copyWith(
      appBarTheme: theme.appBarTheme.copyWith(titleTextStyle: text.titleLarge),
      chipTheme: ChipThemeData(
        color: choiceColor,
        side: BorderSide.none,
        shape: const StadiumBorder(),
        checkmarkColor: scheme.onPrimaryContainer,
        labelStyle: theme.textTheme.labelLarge?.copyWith(
          color: onChoiceColor,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
        elevation: 0,
        pressElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
    );
  }

  /// Al presionar un botón, su contenido se encoge un poco.
  static Widget _pressScale(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) => AnimatedScale(
    scale:
        states.contains(WidgetState.pressed) &&
            !MediaQuery.disableAnimationsOf(context)
        ? 0.94
        : 1,
    duration: const Duration(milliseconds: 120),
    curve: Curves.easeOut,
    child: child,
  );
}

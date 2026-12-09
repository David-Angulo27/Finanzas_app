import 'package:material_ui/material_ui.dart';

import 'finance_colors.dart';
import 'palette.dart';

/// El aspecto de la app antes del rediseño (D62), congelado: lo usan SOLO el
/// recorrido inicial, la cuenta de Google y los teclados de PIN de Ajustes,
/// que deben verse exactamente igual que antes, y los textos y diálogos del
/// bloqueo (siempre en su versión oscura, D64).
/// No cambiar al ajustar el tema de la app ([AppTheme]).
class FrozenTheme extends StatelessWidget {
  const FrozenTheme({required this.child, super.key});

  final Widget child;

  /// Si [context] está dentro de una zona congelada (sus diálogos conservan
  /// la animación de antes).
  static bool isActive(BuildContext context) =>
      Theme.of(context).extension<_FrozenMark>() != null;

  static ThemeData of(Brightness brightness) =>
      brightness == Brightness.dark ? _dark : _light;

  @override
  Widget build(BuildContext context) =>
      Theme(data: of(Theme.of(context).brightness), child: child);

  static final _financeLight = FinanceColors.light.copyWith(
    available: _Cream.ink,
  );

  static final _light = _build(
    const ColorScheme(
      brightness: Brightness.light,
      primary: AppPalette.leaf,
      onPrimary: AppPalette.white,
      primaryContainer: AppPalette.pistachio,
      onPrimaryContainer: AppPalette.forest,
      secondary: AppPalette.forest,
      onSecondary: AppPalette.white,
      secondaryContainer: _Cream.sandDeep,
      onSecondaryContainer: AppPalette.forest,
      tertiary: AppPalette.income,
      onTertiary: AppPalette.white,
      error: AppPalette.errorLight,
      onError: AppPalette.white,
      surface: _Cream.cream,
      onSurface: _Cream.ink,
      onSurfaceVariant: _Cream.inkSoft,
      surfaceContainerLowest: _Cream.creamBright,
      surfaceContainerLow: _Cream.sand,
      surfaceContainer: _Cream.sandNav,
      surfaceContainerHigh: _Cream.sandDeep,
      surfaceContainerHighest: _Cream.sandDeeper,
      outline: _Cream.stone,
      outlineVariant: _Cream.sandLine,
    ),
    _financeLight,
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
    extensions: [finance, const _FrozenMark()],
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

/// Página de la zona congelada: con su tema y la transición de antes.
class FrozenPage<T> extends Page<T> {
  const FrozenPage({required this.child, super.key});

  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) => FrozenRoute<T>(
    settings: this,
    builder: (context) => (ModalRoute.settingsOf(context)! as FrozenPage).child,
  );
}

/// Como `MaterialPageRoute`, pero con el tema y la transición de antes.
class FrozenRoute<T> extends MaterialPageRoute<T> {
  FrozenRoute({required WidgetBuilder builder, super.settings})
    : super(
        builder: (context) => FrozenTheme(child: Builder(builder: builder)),
      );

  static const _transitions = PageTransitionsTheme();

  PageTransitionsBuilder? get _builder =>
      _transitions.builders[Theme.of(navigator!.context).platform];

  @override
  Duration get transitionDuration =>
      _builder?.transitionDuration ?? super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      _builder?.reverseTransitionDuration ?? super.reverseTransitionDuration;

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _transitions.buildTransitions<T>(
    this,
    context,
    animation,
    secondaryAnimation,
    child,
  );
}

class _FrozenMark extends ThemeExtension<_FrozenMark> {
  const _FrozenMark();

  @override
  _FrozenMark copyWith() => this;

  @override
  _FrozenMark lerp(_FrozenMark? other, double t) => this;
}

/// Cremas y beiges de D50, ya fuera del resto de la app.
abstract final class _Cream {
  static const cream = Color(0xFFFEF7F2);
  static const creamBright = Color(0xFFFFFBF8);
  static const sand = Color(0xFFF7ECDE);
  static const sandNav = Color(0xFFF6EADB);
  static const sandDeep = Color(0xFFF3E5CD);
  static const sandDeeper = Color(0xFFE9D9C0);
  static const sandLine = Color(0xFFE6D8C4);
  static const ink = Color(0xFF161614);
  static const inkSoft = Color(0xFF6E675E);
  static const stone = Color(0xFF857D71);
}

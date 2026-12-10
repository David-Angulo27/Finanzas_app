import 'package:cupertino_ui/cupertino_ui.dart'
    show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

import 'app_shapes.dart';

/// Paso entre pantallas al estilo iPhone (D62): la nueva entra deslizando
/// desde la derecha, con el gesto de volver desde el borde. Misma animación
/// de iOS, en 320 ms.
class SoftPageTransitionsBuilder extends PageTransitionsBuilder {
  const SoftPageTransitionsBuilder();

  static const _ios = CupertinoPageTransitionsBuilder();

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 280);

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => MediaQuery.disableAnimationsOf(context)
      ? child
      : _ios.buildTransitions(
          route,
          context,
          animation,
          secondaryAnimation,
          child,
        );
}

/// Panel inferior: como `showModalBottomSheet`, pero sobre toda la app (la
/// isla queda debajo) y con la animación de [AppMotion].
Future<T?> showSoftSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool? showDragHandle,
}) => showModalBottomSheet<T>(
  context: context,
  builder: builder,
  isScrollControlled: isScrollControlled,
  useSafeArea: useSafeArea,
  showDragHandle: showDragHandle,
  useRootNavigator: true,
  sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : AppMotion.style,
);

/// Como `showDialog`, pero crece un poco al aparecer.
Future<T?> showSoftDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) => showDialog<T>(
  context: context,
  barrierDismissible: barrierDismissible,
  animationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : AppMotion.style,
  builder: (context) => _GrowIn(child: Builder(builder: builder)),
);

/// El calendario, con la misma entrada que los diálogos.
Future<DateTime?> showSoftDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
}) {
  _closeKeyboard();
  return showDatePicker(
    context: context,
    initialDate: initialDate,
    firstDate: firstDate,
    lastDate: lastDate,
    helpText: helpText,
    builder: (_, child) => _GrowIn(fade: true, child: child!),
  );
}

/// El selector de rango de fechas, con la misma entrada.
Future<DateTimeRange?> showSoftDateRangePicker({
  required BuildContext context,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initialDateRange,
}) {
  _closeKeyboard();
  return showDateRangePicker(
    context: context,
    firstDate: firstDate,
    lastDate: lastDate,
    initialDateRange: initialDateRange,
    builder: (_, child) => _GrowIn(fade: true, child: child!),
  );
}

/// Suelta el campo que se estaba escribiendo: si no, al cerrar el calendario
/// recupera el foco y el teclado vuelve a abrirse.
void _closeKeyboard() => FocusManager.instance.primaryFocus?.unfocus();

/// Crece de 92 % a 100 % con la animación de su ruta.
class _GrowIn extends StatefulWidget {
  const _GrowIn({required this.child, this.fade = false});

  final Widget child;

  /// El calendario de Material entra en 150 ms y no deja cambiarlo: aquí
  /// lleva su propio fundido, un poco más largo.
  final bool fade;

  @override
  State<_GrowIn> createState() => _GrowInState();
}

class _GrowInState extends State<_GrowIn> with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: AppMotion.duration,
  );
  late final _curve = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.curve,
  );
  late final _scale = Tween(begin: 0.92, end: 1.0).animate(_curve);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaled = ScaleTransition(scale: _scale, child: widget.child);
    return widget.fade
        ? FadeTransition(opacity: _curve, child: scaled)
        : scaled;
  }
}

import 'package:material_ui/material_ui.dart';

/// Entrada sutil de una lista al abrir su pantalla (D62): las primeras filas
/// aparecen una tras otra. Se ve una sola vez; desplazarse o filtrar no la
/// repite.
class ListEntrance extends StatefulWidget {
  const ListEntrance({required this.child, super.key});

  final Widget child;

  @override
  State<ListEntrance> createState() => _ListEntranceState();
}

class _ListEntranceState extends State<ListEntrance>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );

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
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _EntranceScope(animation: _controller, child: widget.child);
}

class _EntranceScope extends InheritedWidget {
  const _EntranceScope({required this.animation, required super.child});

  final Animation<double> animation;

  @override
  bool updateShouldNotify(_EntranceScope old) => old.animation != animation;
}

/// Fila número [index] dentro de una [ListEntrance].
class EntranceItem extends StatelessWidget {
  const EntranceItem({required this.index, required this.child, super.key});

  final int index;
  final Widget child;

  /// Solo se animan las filas que caben en la primera pantalla.
  static const _count = 10;

  @override
  Widget build(BuildContext context) {
    final animation = context
        .dependOnInheritedWidgetOfExactType<_EntranceScope>()
        ?.animation;
    if (animation == null || index >= _count || animation.isCompleted) {
      return child;
    }
    final start = index * 0.05;
    final curve = Interval(start, start + 0.5, curve: Curves.easeOutCubic);
    final move = animation.drive(CurveTween(curve: curve));
    return FadeTransition(
      opacity: move,
      child: SlideTransition(
        position: move.drive(
          Tween(begin: const Offset(0, 0.18), end: Offset.zero),
        ),
        child: child,
      ),
    );
  }
}

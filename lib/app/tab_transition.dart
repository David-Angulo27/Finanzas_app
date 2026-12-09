import 'package:material_ui/material_ui.dart';

import 'theme/app_shapes.dart';

/// Contenedor de las pestañas (D62): conserva el estado de todas, como un
/// `IndexedStack`, pero al cambiar la nueva aparece con un fundido y un
/// desplazamiento corto hacia el lado de su pestaña.
class AnimatedTabs extends StatefulWidget {
  const AnimatedTabs({required this.index, required this.children, super.key});

  final int index;
  final List<Widget> children;

  @override
  State<AnimatedTabs> createState() => _AnimatedTabsState();
}

class _AnimatedTabsState extends State<AnimatedTabs>
    with SingleTickerProviderStateMixin {
  late final _controller =
      AnimationController(vsync: this, duration: AppMotion.duration, value: 1)
        ..addStatusListener((status) {
          // Al terminar, la pestaña anterior deja de pintarse.
          if (status.isCompleted) setState(() => _previous = null);
        });

  late final _fadeIn = CurvedAnimation(
    parent: _controller,
    curve: const Interval(0.1, 1, curve: Curves.easeOut),
  );
  late final _fadeOut = ReverseAnimation(
    CurvedAnimation(
      parent: _controller,
      curve: const Interval(0, 0.45, curve: Curves.easeOut),
    ),
  );
  late final _move = CurvedAnimation(
    parent: _controller,
    curve: AppMotion.curve,
  );

  int? _previous;

  @override
  void didUpdateWidget(AnimatedTabs old) {
    super.didUpdateWidget(old);
    if (old.index == widget.index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _previous = null;
      _controller.value = 1;
      return;
    }
    _previous = old.index;
    _controller.value = 0;
    // El primer cuadro de una pestaña nueva es pesado: se arma quieta y la
    // animación empieza en el siguiente.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _controller.forward();
    });
  }

  @override
  void dispose() {
    _fadeIn.dispose();
    _move.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final previous = _previous;
    final forward = previous == null || widget.index > previous;
    final slideIn = Tween(
      begin: Offset(forward ? 0.06 : -0.06, 0),
      end: Offset.zero,
    ).animate(_move);
    return Stack(
      fit: StackFit.expand,
      children: [
        for (final (i, child) in widget.children.indexed)
          _Tab(
            key: ValueKey(i),
            visible: i == widget.index || i == previous,
            active: i == widget.index,
            opacity: i == widget.index ? _fadeIn : _fadeOut,
            offset: i == widget.index
                ? slideIn
                : const AlwaysStoppedAnimation(Offset.zero),
            child: child,
          ),
      ],
    );
  }
}

/// Siempre la misma estructura de widgets, para no perder el estado de la
/// pestaña cuando entra o sale.
class _Tab extends StatelessWidget {
  const _Tab({
    required this.visible,
    required this.active,
    required this.opacity,
    required this.offset,
    required this.child,
    super.key,
  });

  final bool visible;
  final bool active;
  final Animation<double> opacity;
  final Animation<Offset> offset;
  final Widget child;

  @override
  Widget build(BuildContext context) => Offstage(
    offstage: !visible,
    child: TickerMode(
      enabled: visible,
      child: IgnorePointer(
        ignoring: !active,
        child: ExcludeFocus(
          excluding: !active,
          child: ExcludeSemantics(
            excluding: !active,
            child: FadeTransition(
              opacity: opacity,
              child: SlideTransition(position: offset, child: child),
            ),
          ),
        ),
      ),
    ),
  );
}

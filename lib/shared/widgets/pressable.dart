import 'package:material_ui/material_ui.dart';

/// Encoge un poco a [child] mientras se presiona (D62). Solo es visual: el
/// toque lo sigue atendiendo el propio [child].
class Pressable extends StatefulWidget {
  const Pressable({required this.child, this.scale = 0.96, super.key});

  final Widget child;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  Offset? _down;

  void _set(Offset? down) {
    if ((_down == null) == (down == null)) return;
    setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (e) => _set(e.position),
    // Si el dedo se mueve es un desplazamiento, no un toque.
    onPointerMove: (e) {
      final down = _down;
      if (down != null && (e.position - down).distance > 10) _set(null);
    },
    onPointerUp: (_) => _set(null),
    onPointerCancel: (_) => _set(null),
    child: AnimatedScale(
      scale: _down != null && !MediaQuery.disableAnimationsOf(context)
          ? widget.scale
          : 1,
      duration: const Duration(milliseconds: 130),
      curve: Curves.easeOut,
      child: widget.child,
    ),
  );
}

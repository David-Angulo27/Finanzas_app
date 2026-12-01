import 'package:material_ui/material_ui.dart';

/// Aparece con un fundido que empieza DESPUÉS de su primer cuadro.
///
/// Para pantallas cuyo primer cuadro es pesado (Inicio: ~45 ms en un teléfono
/// de gama media al armarse por primera vez). Con una transición normal ese
/// cuadro cae en plena animación y se nota un salto; así se arma sin que nada
/// se mueva y luego aparece suave, cuando ya solo cuesta pintarla.
class EnterFade extends StatefulWidget {
  const EnterFade({required this.child, super.key});

  final Widget child;

  @override
  State<EnterFade> createState() => _EnterFadeState();
}

class _EnterFadeState extends State<EnterFade>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 250),
  );
  late final _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOut,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else if (_controller.isDismissed) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _opacity.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      FadeTransition(opacity: _opacity, child: widget.child);
}

import 'dart:async';
import 'dart:ui' show clampDouble;

import 'package:flutter/services.dart';
import 'package:lottie/lottie.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/palette.dart';

/// Animación de entrada (D64): la moneda salta, rueda y se vuelve la "O" de
/// "HOYMONI". Empieza con la moneda igual que en el arranque nativo (mismo
/// fondo, sitio y tamaño), para que el paso de uno a otra no se note.
///
/// Se ve una vez. Termina cuando el logo ya está armado y [ready] es
/// verdadero; si la app tarda más, el logo se queda quieto hasta que esté
/// lista. Un toque la salta. Con "quitar animaciones" solo se ve el logo.
class BrandIntro extends StatefulWidget {
  const BrandIntro({
    required this.ready,
    required this.onFinished,
    this.onLeaving,
    super.key,
  });

  /// La pantalla de destino ya se puede mostrar.
  final bool ready;

  /// Empieza a desvanecerse: ya se ve lo que hay debajo.
  final VoidCallback? onLeaving;

  /// Terminó de desvanecerse; quien la muestra la retira.
  final VoidCallback onFinished;

  static const name = 'Hoymoni';
  static const asset = 'assets/intro/hoymoni_splash.json';

  /// Desvanecimiento final que deja ver el destino.
  static const fade = Duration(milliseconds: 200);

  /// Tamaño en pantalla de cada unidad de la animación (1080×1920).
  ///
  /// Lo normal es que la moneda (380 unidades) mida los 149 dp de la del
  /// arranque nativo. No se usa `BoxFit.cover` porque en pantallas 20:9
  /// cortaba la "H" y la "I": como mucho, el nombre (870 unidades) ocupa el
  /// ancho con un margen. Y como poco se cubre el ancho; arriba y abajo
  /// sigue el mismo color de fondo, sin franjas.
  static double scaleFor(double width) =>
      clampDouble(149 / 380, width / 1080, width / 918);

  @override
  State<BrandIntro> createState() => _BrandIntroState();
}

class _BrandIntroState extends State<BrandIntro> with TickerProviderStateMixin {
  LottieComposition? _composition;
  late final _play = AnimationController(vsync: this)
    ..addListener(_maybeLeave);
  late final _exit = AnimationController(
    vsync: this,
    duration: BrandIntro.fade,
  );

  /// Punto (0 → 1) en que el logo ya está completo.
  double _logoDone = 1;
  bool _leaving = false;

  @override
  void initState() {
    super.initState();
    // Hasta tener la animación no se pinta nada: sigue el arranque nativo,
    // con su moneda.
    WidgetsBinding.instance.deferFirstFrame();
    unawaited(_load());
  }

  Future<void> _load() async {
    LottieComposition? composition;
    try {
      composition = await LottieComposition.fromByteData(
        await rootBundle.load(BrandIntro.asset),
      );
    } on Object {
      // Sin animación se entra igual, sobre el color de fondo.
    }
    WidgetsBinding.instance.allowFirstFrame();
    if (!mounted) return;
    if (composition == null) {
      _play.value = 1;
      return;
    }
    setState(() {
      _composition = composition;
      _logoDone = composition?.getMarker('logo_completo')?.start ?? 1;
    });
    _play.duration = composition.duration;
    if (MediaQuery.disableAnimationsOf(context)) {
      _play.value = 1;
    } else {
      unawaited(_play.forward());
    }
  }

  @override
  void didUpdateWidget(BrandIntro oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Después de este cuadro: avisa a otros widgets.
    if (widget.ready && !oldWidget.ready) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeLeave());
    }
  }

  @override
  void dispose() {
    _play.dispose();
    _exit.dispose();
    super.dispose();
  }

  void _maybeLeave() {
    if (!mounted || _leaving || !widget.ready || _play.value < _logoDone) {
      return;
    }
    _leaving = true;
    widget.onLeaving?.call();
    _exit.forward().whenCompleteOrCancel(() {
      if (mounted) widget.onFinished();
    });
  }

  void _skip() {
    if (_composition == null || _leaving) return;
    _play.value = 1;
    _maybeLeave();
  }

  @override
  Widget build(BuildContext context) {
    final scale = BrandIntro.scaleFor(MediaQuery.sizeOf(context).width);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
      ),
      child: Semantics(
        label: BrandIntro.name,
        textDirection: TextDirection.ltr,
        container: true,
        child: ExcludeSemantics(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _skip,
            child: FadeTransition(
              opacity: ReverseAnimation(_exit),
              child: RepaintBoundary(
                child: ColoredBox(
                  color: AppPalette.brandNight,
                  child: ClipRect(
                    child: OverflowBox(
                      minWidth: 0,
                      minHeight: 0,
                      maxWidth: double.infinity,
                      maxHeight: double.infinity,
                      child: Lottie(
                        composition: _composition,
                        controller: _play,
                        width: 1080 * scale,
                        height: 1920 * scale,
                        fit: BoxFit.fill,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

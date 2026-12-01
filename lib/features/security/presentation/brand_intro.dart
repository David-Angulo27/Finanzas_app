import 'package:material_ui/material_ui.dart';

import '../../../app/theme/palette.dart';

/// Presentación de marca al entrar a la app (D55): un círculo verde se
/// expande desde el centro, aparece el ícono y las letras de "Hoymoni" caen
/// una a una con un rebote corto.
///
/// Ligera a propósito: dos `AnimationController`, un pintor para el círculo
/// y transiciones que solo repintan (no reconstruyen widgets en cada
/// cuadro); sin video, 3D, imágenes extra ni dependencias. No espera un
/// tiempo fijo: termina en cuanto acaba su propio movimiento (≈1 s) y
/// [ready] es verdadero; si la app tarda más, el logo se queda quieto hasta
/// que esté lista. Un toque la salta.
class BrandIntro extends StatefulWidget {
  const BrandIntro({required this.ready, required this.onFinished, super.key});

  /// La app ya tiene lo que necesita para pintar el inicio.
  final bool ready;

  /// Se llama al terminar de desvanecerse; quien la muestra la retira.
  final VoidCallback onFinished;

  static const name = 'Hoymoni';

  /// Duración del movimiento completo (círculo, ícono y letras).
  static const revealDuration = Duration(milliseconds: 1100);

  /// Duración del desvanecimiento final que deja ver el inicio.
  static const exitDuration = Duration(milliseconds: 240);

  @override
  State<BrandIntro> createState() => _BrandIntroState();
}

class _BrandIntroState extends State<BrandIntro> with TickerProviderStateMixin {
  // Tiempos dentro del movimiento (0 → 1 de [BrandIntro.revealDuration]).
  static const _bloomEnd = 0.32;
  static const _iconStart = 0.2;
  static const _iconEnd = 0.55;
  static const _lettersStart = 0.36;
  static const _letterStagger = 0.045;
  static const _letterLength = 0.34;

  late final _reveal = AnimationController(
    vsync: this,
    duration: BrandIntro.revealDuration,
  )..addStatusListener((_) => _maybeExit());

  late final _exit = AnimationController(
    vsync: this,
    duration: BrandIntro.exitDuration,
  );

  // Se crean una sola vez: los widgets de abajo solo las escuchan.
  late final _bloom = _reveal.drive(
    CurveTween(curve: const Interval(0, _bloomEnd, curve: Curves.easeOutCubic)),
  );
  late final _iconOpacity = _reveal.drive(
    CurveTween(curve: const Interval(_iconStart, 0.4)),
  );
  late final _iconScale = _reveal
      .drive(
        CurveTween(
          curve: const Interval(
            _iconStart,
            _iconEnd,
            curve: Curves.easeOutBack,
          ),
        ),
      )
      .drive(Tween<double>(begin: 0.6, end: 1));
  late final _letters = [
    for (var i = 0; i < BrandIntro.name.length; i++)
      _reveal.drive(
        CurveTween(
          curve: Interval(
            _lettersStart + i * _letterStagger,
            _lettersStart + i * _letterStagger + _letterLength,
          ),
        ),
      ),
  ];

  @override
  void initState() {
    super.initState();
    _reveal.forward();
  }

  @override
  void didUpdateWidget(BrandIntro oldWidget) {
    super.didUpdateWidget(oldWidget);
    _maybeExit();
  }

  @override
  void dispose() {
    _reveal.dispose();
    _exit.dispose();
    super.dispose();
  }

  /// Se desvanece cuando el movimiento acabó y la app está lista.
  void _maybeExit() {
    if (!_reveal.isCompleted || !widget.ready || !_exit.isDismissed) return;
    _exit.forward().whenCompleteOrCancel(() {
      if (mounted) widget.onFinished();
    });
  }

  void _skip() {
    _reveal.value = 1;
    _maybeExit();
  }

  @override
  Widget build(BuildContext context) {
    final letterStyle = Theme.of(context).textTheme.displaySmall?.copyWith(
      color: AppPalette.nightInk,
      fontWeight: FontWeight.w800,
      height: 1,
    );
    return Semantics(
      label: BrandIntro.name,
      container: true,
      child: ExcludeSemantics(
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _skip,
          child: FadeTransition(
            opacity: ReverseAnimation(_exit),
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _GreenBloomPainter(
                  progress: _bloom,
                  background: Theme.of(context).colorScheme.surface,
                ),
                // Con letra grande del sistema el nombre se reduce para caber,
                // en vez de desbordarse.
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FadeTransition(
                            opacity: _iconOpacity,
                            child: ScaleTransition(
                              scale: _iconScale,
                              child: const _Icon(),
                            ),
                          ),
                          const SizedBox(width: 14),
                          for (var i = 0; i < _letters.length; i++)
                            _Letter(
                              letter: BrandIntro.name[i],
                              style: letterStyle,
                              animation: _letters[i],
                            ),
                        ],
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

/// El ícono tal cual, sobre un cuadro oscuro redondeado como el ícono de la
/// app (sobre el verde, el aro del logo se perdería).
class _Icon extends StatelessWidget {
  const _Icon();

  @override
  Widget build(BuildContext context) => Container(
    width: 60,
    height: 60,
    padding: const EdgeInsets.all(7),
    decoration: BoxDecoration(
      color: AppPalette.night,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Image.asset('assets/brand/logo.png', excludeFromSemantics: true),
  );
}

/// Una letra que cae y, al llegar, se pasa un poco y vuelve (rebote corto).
class _Letter extends StatelessWidget {
  const _Letter({
    required this.letter,
    required this.style,
    required this.animation,
  });

  final String letter;
  final TextStyle? style;

  /// 0 → arriba e invisible; 1 → en su sitio.
  final Animation<double> animation;

  // Cae desde 0,65 de su altura (~26 px); `easeOutBack` se pasa ~10 % del
  // recorrido al llegar: unos 3 px de rebote.
  static final _fall = Tween<Offset>(
    begin: const Offset(0, -0.65),
    end: Offset.zero,
  ).chain(CurveTween(curve: Curves.easeOutBack));
  static final _fade = CurveTween(curve: const Interval(0, 0.35));

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: animation.drive(_fade),
    child: SlideTransition(
      position: animation.drive(_fall),
      child: Text(letter, style: style),
    ),
  );
}

/// Círculo verde que crece desde el centro hasta cubrir la pantalla. El
/// degradado está fijo a la pantalla (no al círculo): el centro se ve
/// brillante y los bordes más profundos mientras se expande.
class _GreenBloomPainter extends CustomPainter {
  _GreenBloomPainter({required this.progress, required this.background})
    : super(repaint: progress);

  final Animation<double> progress;
  final Color background;

  static const _gradient = RadialGradient(
    colors: [
      AppPalette.neon,
      AppPalette.olive,
      AppPalette.sprout,
      AppPalette.leaf,
    ],
    stops: [0, 0.35, 0.7, 1],
    radius: 0.9,
  );

  // El degradado se calcula una vez por tamaño, no en cada cuadro.
  Size? _shaderSize;
  final _bloomPaint = Paint();
  late final _backgroundPaint = Paint()..color = background;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    if (_shaderSize != size) {
      _shaderSize = size;
      _bloomPaint.shader = _gradient.createShader(rect);
    }
    final t = progress.value;
    // Ya cubierto: solo el verde, sin el fondo debajo.
    if (t < 1) canvas.drawRect(rect, _backgroundPaint);
    // Hasta la esquina: al final cubre todo.
    canvas.drawCircle(rect.center, rect.center.distance * t, _bloomPaint);
  }

  @override
  bool shouldRepaint(_GreenBloomPainter oldDelegate) =>
      oldDelegate.background != background;
}

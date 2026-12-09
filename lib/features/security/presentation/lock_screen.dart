import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/app_lock.dart';
import '../../../app/di.dart';
import '../../../app/home_entrance.dart';
import '../../../app/theme/frozen_theme.dart';
import '../../../app/theme/palette.dart';
import '../../../domain/security/security.dart';
import '../../../shared/widgets/dialogs.dart';
import 'lock_pad.dart';

/// Muestra la app (o la pantalla de bloqueo encima, sin desmontarla: lo que
/// estaba a medio escribir se conserva) y avisa al bloqueo cuando la app
/// sale o vuelve del primer plano.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final lock = ref.read(appLockProvider.notifier);
    switch (state) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        lock.appLeft();
      case AppLifecycleState.resumed:
        lock.appReturned();
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(appLockProvider.select((s) => s.status));
    final accountLoaded = ref.watch(accountProvider.select((a) => a.loaded));
    final brightness = Theme.of(context).brightness;
    final dark = brightness == Brightness.dark;
    // La animación de entrada tapa la app: el bloqueo (y su huella) espera
    // a que termine.
    final covered = ref.watch(introShowingProvider);
    final hidden = status != LockStatus.unlocked;
    return Stack(
      children: [
        // La app sigue montada pero no se pinta, no anima y no es accesible
        // mientras está bloqueada.
        Offstage(
          offstage: hidden,
          child: TickerMode(
            enabled: !hidden,
            child: ExcludeSemantics(
              excluding: hidden,
              // La entrada y el bloqueo son oscuros y dejan claros los
              // íconos de la barra de estado: aquí vuelven a los de la app.
              child: AnnotatedRegion<SystemUiOverlayStyle>(
                value: SystemUiOverlayStyle(
                  statusBarColor: Colors.transparent,
                  statusBarIconBrightness: dark
                      ? Brightness.light
                      : Brightness.dark,
                  statusBarBrightness: brightness,
                ),
                child: widget.child,
              ),
            ),
          ),
        ),
        // Hasta saber si está bloqueada y cómo entró (cuenta), no se pinta
        // ninguna pantalla: así no se ve un instante la equivocada.
        if (status == LockStatus.loading || !accountLoaded)
          ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: const SizedBox.expand(),
          ),
        // Navegador propio: da a la pantalla de bloqueo un Overlay (para
        // tooltips) y dónde abrir diálogos, ya que está por encima del
        // navegador de la app.
        // Aparece de inmediato y, al desbloquear, se desvanece.
        AnimatedSwitcher(
          duration: Duration.zero,
          reverseDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          transitionBuilder: (child, animation) => AnimatedBuilder(
            animation: animation,
            builder: (context, child) => IgnorePointer(
              ignoring: animation.status == AnimationStatus.reverse,
              child: FadeTransition(opacity: animation, child: child),
            ),
            child: child,
          ),
          child: status == LockStatus.locked && !covered
              ? HeroControllerScope.none(
                  child: Navigator(
                    onGenerateRoute: (_) => PageRouteBuilder<void>(
                      pageBuilder: (_, _, _) => const LockScreen(),
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

/// Pantalla de desbloqueo: PIN o huella.
class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key});

  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String? _message;
  Timer? _countdown;

  @override
  void initState() {
    super.initState();
    _startCountdownIfNeeded();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ref.read(appLockProvider).biometricsAvailable) {
        unawaited(_biometrics());
      }
    });
  }

  @override
  void dispose() {
    _countdown?.cancel();
    super.dispose();
  }

  Duration get _remaining => ref
      .read(appLockProvider)
      .lockout
      .remaining(ref.read(clockProvider).now());

  void _startCountdownIfNeeded() {
    _countdown?.cancel();
    if (_remaining <= Duration.zero) return;
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) return;
      if (_remaining <= Duration.zero) {
        timer.cancel();
        setState(() => _message = null);
      } else {
        setState(() {});
      }
    });
  }

  Future<bool> _submit(String pin) async {
    final result = await ref.read(appLockProvider.notifier).submitPin(pin);
    final accepted = result is PinAccepted;
    if (!mounted) return accepted;
    setState(() {
      _message = switch (result) {
        PinAccepted() => null,
        PinRejected(:final attemptsBeforeWait) =>
          attemptsBeforeWait <= 2
              ? 'PIN incorrecto. Después de $attemptsBeforeWait '
                    '${attemptsBeforeWait == 1 ? 'intento más' : 'intentos más'} '
                    'tendrás que esperar.'
              : 'PIN incorrecto.',
        PinMustWait() => null,
      };
    });
    _startCountdownIfNeeded();
    return accepted;
  }

  Future<void> _biometrics() async {
    await ref.read(appLockProvider.notifier).unlockWithBiometrics();
  }

  static String _format(Duration d) {
    final s = d.inSeconds + (d.inMilliseconds % 1000 > 0 ? 1 : 0);
    if (s < 60) return '$s s';
    final m = s ~/ 60;
    final rest = (s % 60).toString().padLeft(2, '0');
    return m < 60 ? '$m:$rest min' : '${m ~/ 60} h ${m % 60} min';
  }

  @override
  Widget build(BuildContext context) {
    final lock = ref.watch(appLockProvider);
    final email = ref.watch(accountProvider.select((a) => a.user?.email));
    final remaining = lock.lockout.remaining(ref.read(clockProvider).now());
    final waiting = remaining > Duration.zero;
    final message = waiting
        ? 'Demasiados intentos. Intenta de nuevo en ${_format(remaining)}.'
        : _message;

    // Siempre oscura, con cualquier tema de la app.
    return Theme(
      data: FrozenTheme.of(Brightness.dark),
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: const SystemUiOverlayStyle(
          statusBarColor: Colors.transparent,
          statusBarIconBrightness: Brightness.light,
          statusBarBrightness: Brightness.dark,
        ),
        child: Scaffold(
          key: const Key('lock-screen'),
          backgroundColor: AppPalette.brandNight,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final keySize = _keySize(constraints.biggest);
                return SingleChildScrollView(
                  // El resplandor llega hasta detrás de la barra de estado.
                  clipBehavior: Clip.none,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minWidth: constraints.maxWidth,
                      minHeight: constraints.maxHeight,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Column(
                          children: [
                            const _GlowingCoin(),
                            const SizedBox(height: 18),
                            _Header(email: email),
                            const SizedBox(height: 18),
                          ],
                        ),
                        LockPad(
                          // Con bloqueo siempre hay un largo guardado.
                          length: lock.settings.pinLength ?? PinRules.minLength,
                          keySize: keySize,
                          enabled: !waiting,
                          onSubmit: _submit,
                          message: _Message(message),
                          biometrics: lock.biometricsAvailable
                              ? IconButton(
                                  key: const Key('lock-biometrics'),
                                  iconSize: 34,
                                  color: AppPalette.white,
                                  tooltip: 'Usar huella o rostro',
                                  onPressed: _biometrics,
                                  icon: const Icon(Icons.fingerprint),
                                )
                              : null,
                        ),
                        Builder(builder: _forgotButton),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  /// 78 como en iPhone; menos si la pantalla es baja o angosta. Si aun así
  /// no cabe (letra muy grande, apaisado), se puede deslizar.
  static double _keySize(Size space) {
    // Teclas a lo ancho: 3 y dos espacios de 0,3; a lo alto: 4 y tres de 0,2.
    final byWidth = (space.width - 48) / 3.6;
    // 280: lo demás (moneda, textos, círculos y mensaje).
    final byHeight = (space.height - 280) / 4.6;
    return math.max(52, math.min(78, math.min(byWidth, byHeight)));
  }

  Widget _forgotButton(BuildContext context) => TextButton(
    style: TextButton.styleFrom(foregroundColor: _softWhite),
    onPressed: () => showInfoDialog(
      context,
      title: '¿Olvidaste tu PIN?',
      message:
          'Por seguridad, el PIN no se puede recuperar: solo '
          'existe en este teléfono.\n\n'
          'Si activaste la huella o el rostro, úsalos y luego '
          'cambia el PIN en Ajustes › Seguridad.\n\n'
          'Si no, la única salida es borrar los datos de la '
          'app desde los ajustes de Android y restaurar tu '
          'última copia de seguridad.',
    ),
    child: const Text('¿Olvidaste tu PIN?'),
  );
}

/// Gris claro sobre el fondo de marca (contraste ≈ 9:1).
final _softWhite = AppPalette.white.withValues(alpha: 0.68);

/// La moneda de Hoymoni sobre un resplandor verde.
class _GlowingCoin extends StatelessWidget {
  const _GlowingCoin();

  static const _size = 72.0;
  static const _glow = 170.0;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: _size,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: -_glow,
          top: -_glow,
          right: -_glow,
          bottom: -_glow,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  colors: [
                    AppPalette.brandGlow,
                    AppPalette.brandGlow.withValues(alpha: 0.35),
                    AppPalette.brandGlow.withValues(alpha: 0),
                  ],
                  stops: const [0, 0.5, 1],
                ),
              ),
            ),
          ),
        ),
        Image.asset(
          'assets/brand/logo.png',
          width: _size,
          height: _size,
          filterQuality: FilterQuality.medium,
          excludeFromSemantics: true,
        ),
      ],
    ),
  );
}

/// "Ingresa tu código" y, si entró con Google, su correo.
class _Header extends StatelessWidget {
  const _Header({required this.email});

  final String? email;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 32),
      child: Column(
        children: [
          Text(
            'Ingresa tu código',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge?.copyWith(
              color: AppPalette.white,
            ),
          ),
          if (email case final email? when email.isNotEmpty) ...[
            const SizedBox(height: 4),
            MiddleEllipsis(
              email,
              key: const Key('lock-email'),
              style: theme.textTheme.bodySmall!.copyWith(color: _softWhite),
            ),
          ],
        ],
      ),
    );
  }
}

/// Error o espera. Guarda su lugar para que el teclado no salte al aparecer.
class _Message extends StatelessWidget {
  const _Message(this.message);

  final String? message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        child: Center(
          heightFactor: 1,
          child: Text(
            message ?? '',
            key: const Key('lock-message'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      ),
    );
  }
}

/// Texto de una línea que, si no cabe, se corta por el centro: en un correo
/// se siguen viendo el comienzo y el dominio.
class MiddleEllipsis extends StatelessWidget {
  const MiddleEllipsis(this.text, {required this.style, super.key});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final painter = TextPainter(
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      );
      bool fits(String candidate) {
        painter
          ..text = TextSpan(text: candidate, style: style)
          ..layout();
        return painter.width <= constraints.maxWidth;
      }

      var shown = text;
      for (var kept = text.length - 1; kept > 2 && !fits(shown); kept--) {
        final start = text.substring(0, (kept + 1) ~/ 2);
        shown = '$start…${text.substring(text.length - kept ~/ 2)}';
      }
      painter.dispose();
      return Text(
        shown,
        maxLines: 1,
        softWrap: false,
        semanticsLabel: text,
        style: style,
      );
    },
  );
}

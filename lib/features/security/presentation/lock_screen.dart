import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/app_lock.dart';
import '../../../app/di.dart';
import '../../../app/home_entrance.dart';
import '../../../shared/widgets/dialogs.dart';
import 'brand_intro.dart';
import 'pin_pad.dart';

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
  /// Presentación de marca al entrar (D55).
  bool _intro = false;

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

  /// Lo que el inicio necesita para pintarse ya cargó (o falló: el inicio
  /// muestra su propio estado). Solo se vigila mientras dura la
  /// presentación.
  bool _contentReady() => [
    ref.watch(accountBalancesProvider),
    ref.watch(transactionsProvider),
    ref.watch(totalsProvider),
  ].every((v) => v.hasValue || v.hasError);

  @override
  Widget build(BuildContext context) {
    // Al entrar: al abrir la app (con o sin PIN) y tras cada PIN, huella o
    // rostro correctos. Volver a la app sin bloqueo no la repite. Con
    // "quitar animaciones" del sistema se entra directo.
    ref.listen(appLockProvider.select((s) => s.status), (_, next) {
      if (next == LockStatus.unlocked &&
          !MediaQuery.disableAnimationsOf(context)) {
        setState(() => _intro = true);
        ref.read(introShowingProvider.notifier).set(showing: true);
      } else if (next == LockStatus.locked && _intro) {
        setState(() => _intro = false);
        ref.read(introShowingProvider.notifier).set(showing: false);
      }
    });
    final status = ref.watch(appLockProvider.select((s) => s.status));
    final accountLoaded = ref.watch(accountProvider.select((a) => a.loaded));
    final hidden = status != LockStatus.unlocked;
    return Stack(
      children: [
        // La app sigue montada pero no se pinta, no anima y no es accesible
        // mientras está bloqueada.
        Offstage(
          offstage: hidden,
          child: TickerMode(
            enabled: !hidden,
            child: ExcludeSemantics(excluding: hidden, child: widget.child),
          ),
        ),
        // Hasta saber si está bloqueada y cómo entró (cuenta), no se pinta
        // ninguna pantalla: así no se ve un instante la equivocada.
        if (status == LockStatus.loading || !accountLoaded)
          ColoredBox(
            color: Theme.of(context).colorScheme.surface,
            child: const SizedBox.expand(),
          ),
        if (_intro && status == LockStatus.unlocked)
          BrandIntro(
            ready: accountLoaded && _contentReady(),
            onFinished: () {
              setState(() => _intro = false);
              ref.read(introShowingProvider.notifier).set(showing: false);
            },
          ),
        // Navegador propio: da a la pantalla de bloqueo un Overlay (para
        // tooltips) y dónde abrir diálogos, ya que está por encima del
        // navegador de la app.
        if (status == LockStatus.locked)
          HeroControllerScope.none(
            child: Navigator(
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (_, _, _) => const LockScreen(),
              ),
            ),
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

  Future<void> _submit(String pin) async {
    final result = await ref.read(appLockProvider.notifier).submitPin(pin);
    if (!mounted) return;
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
    final theme = Theme.of(context);
    final remaining = lock.lockout.remaining(ref.read(clockProvider).now());
    final waiting = remaining > Duration.zero;
    final message = waiting
        ? 'Demasiados intentos. Intenta de nuevo en ${_format(remaining)}.'
        : _message;

    return Scaffold(
      key: const Key('lock-screen'),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/brand/logo.png',
                  width: 64,
                  height: 64,
                  excludeFromSemantics: true,
                ),
                const SizedBox(height: 12),
                Text('Hoymoni', style: theme.textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text('Ingresa tu PIN', style: theme.textTheme.bodyLarge),
                const SizedBox(height: 24),
                PinPad(
                  length: lock.settings.pinLength,
                  enabled: !waiting,
                  onSubmit: _submit,
                  extraAction: lock.biometricsAvailable
                      ? IconButton(
                          key: const Key('lock-biometrics'),
                          iconSize: 32,
                          tooltip: 'Usar huella o rostro',
                          onPressed: _biometrics,
                          icon: const Icon(Icons.fingerprint),
                        )
                      : null,
                ),
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 32),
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
                TextButton(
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
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

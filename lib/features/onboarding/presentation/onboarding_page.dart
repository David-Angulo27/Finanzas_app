import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/app_lock.dart';
import '../../../app/di.dart';
import '../../../app/home_entrance.dart';
import '../../../app/privacy.dart';
import '../../../app/theme/onboarding_palette.dart';
import '../../../data/io/table_file.dart';
import '../../../domain/account/account.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../account/presentation/welcome_page.dart';
import '../../capture/presentation/auto_capture_page.dart';
import '../../capture/presentation/capture_intro.dart';
import '../../privacy/presentation/privacy_tick.dart';
import '../../profile/avatar/avatar_models.dart';
import '../../profile/avatar/avatar_motion.dart';
import '../../profile/presentation/avatar_view.dart';
import '../../security/presentation/security_page.dart';
import 'onboarding_art.dart';
import 'onboarding_hero.dart';
import 'onboarding_widgets.dart';

/// Recorrido inicial (D57, D65), después de la presentación de marca:
/// bienvenida, cuenta de Google, avatar, siete pasos que muestran la app (uno
/// ofrece activar la captura automática, D66) y el PIN. Un mismo avatar acompaña todo el recorrido.
///
/// Se avanza deslizando o con los botones, pero del paso de la cuenta no se
/// pasa sin elegir. "Omitir" lleva al siguiente paso que pide una decisión:
/// la cuenta, si falta, y si no, el PIN. El nombre y la moneda se cambian en
/// Ajustes; con Google se toma su primer nombre.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  static const _count = 11;
  static const _accountStep = 1;
  static const _avatarStep = 2;
  static const _lastStep = _count - 1;

  final _pages = PageController();
  final _hero = GlobalKey<OnboardingHeroState>();

  /// Por dónde va el recorrido, con decimales mientras se desliza.
  final _page = ValueNotifier<double>(0);

  /// Giro del avatar con el dedo, en su paso.
  final _spin = ValueNotifier<double>(0);

  int _step = 0;
  String? _avatarKey;
  bool _saving = false;

  /// Cuántas veces se ha pedido ir a un paso con los botones: mientras va en
  /// camino, los pasos intermedios no cuentan.
  int _trips = 0;
  bool _traveling = false;

  @override
  void initState() {
    super.initState();
    _pages.addListener(() => _page.value = _pages.page ?? _page.value);
    // Los cuatro modelos, listos antes de que se vean.
    unawaited(AvatarModels.loadAll());
    // Saluda al verse: si la animación de entrada tapa la app, al terminar.
    ref.listenManual(introShowingProvider, (_, showing) {
      if (showing) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _react();
      });
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    _pages.dispose();
    _page.dispose();
    _spin.dispose();
    super.dispose();
  }

  bool get _accountPending =>
      ref.read(accountProvider).mode == AccountMode.undecided;

  AvatarConfig get _avatar => AvatarConfig.parse(_avatarKey);

  void _react() => _hero.currentState?.react(HeroSpot.all[_step].move);

  Future<void> _goTo(int step) async {
    if (step == _step) return;
    final trip = ++_trips;
    _traveling = true;
    _arrive(step);
    if (MediaQuery.disableAnimationsOf(context)) {
      // Con el paso de la cuenta recién resuelto, los siguientes aparecen
      // en el próximo cuadro.
      await WidgetsBinding.instance.endOfFrame;
      if (mounted && _pages.hasClients) _pages.jumpToPage(step);
    } else {
      await _pages.animateToPage(
        step,
        duration: const Duration(milliseconds: 700),
        curve: Curves.easeInOutCubic,
      );
    }
    if (!mounted || trip != _trips) return;
    _traveling = false;
    // Pudo quedar en otro si el usuario deslizó a mitad de camino.
    _arrive(_page.value.round());
  }

  /// El recorrido quedó en [step].
  void _arrive(int step) {
    if (step == _step) return;
    setState(() => _step = step);
    _react();
  }

  void _next() => _goTo(_step + 1);
  void _back() => _goTo(_step - 1);

  /// Otro personaje, con las flechas.
  void _cycleAvatar(int by) {
    const styles = AvatarStyle.values;
    final next = styles[(_avatar.style.index + by) % styles.length];
    setState(() => _avatarKey = _avatar.withStyle(next).key);
    _hero.currentState?.react(AvatarMove.jump);
  }

  Future<void> _skip() async {
    if (_step < _accountStep && _accountPending) return _goTo(_accountStep);
    if (_step == _accountStep && _accountPending) {
      if (!ref.read(privacyProvider).accepted &&
          !ref.read(privacyTickProvider)) {
        return _snack(PrivacyTickBox.missing);
      }
      try {
        if (!ref.read(privacyProvider).accepted) {
          await ref.read(privacyProvider.notifier).accept();
        }
        await ref.read(accountProvider.notifier).continueWithoutAccount();
      } on Object catch (e) {
        if (mounted) _snack('No se pudo guardar: $e');
        return;
      }
    }
    if (mounted) await _goTo(_lastStep);
  }

  Future<void> _activateCapture() async {
    setState(() => _saving = true);
    await enableCapture(context, ref);
    if (!mounted) return;
    setState(() => _saving = false);
    await _goTo(CaptureIntroStep.step + 1);
  }

  Future<void> _createPin() async {
    final pin = await createPin(context);
    if (pin == null || !mounted) return;
    setState(() => _saving = true);
    try {
      // El mismo PIN de Ajustes › Seguridad (D46), no uno aparte.
      await ref.read(securityRepositoryProvider).setPin(pin);
      await ref.read(appLockProvider.notifier).reload();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack('No se pudo guardar el PIN: $e');
      return;
    }
    await _finish();
  }

  Future<void> _finish() async {
    setState(() => _saving = true);
    try {
      final user = ref.read(accountProvider).user;
      await ref
          .read(profileRepositoryProvider)
          .completeOnboarding(
            displayName: user?.firstName,
            avatarKey: _avatarKey,
          );
      // La navegación ocurre sola: el router observa el perfil.
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      _snack('No se pudo guardar: $e');
    }
  }

  void _snack(String message) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));

  Widget _buildStep(int step) => switch (step) {
    0 => const OnboardingStep(
      step: 0,
      art: WelcomeArt(),
      children: [
        StepTitle('¡Bienvenido a Hoymoni!'),
        StepText(
          'Tu aliado para organizar, controlar y hacer crecer tu dinero de '
          'forma simple y segura.',
        ),
      ],
    ),
    _accountStep => GoogleAccountStep(onDone: () => _goTo(_avatarStep)),
    _avatarStep => OnboardingStep(
      step: _avatarStep,
      stage: AvatarStage(
        onCycle: _cycleAvatar,
        onTurn: (by) => _spin.value += by,
        onTurnEnd: () => _spin.value = 0,
        onTap: () => _hero.currentState?.react(AvatarMove.jump),
      ),
      children: [
        const StepTitle('Elige y modifica tu avatar'),
        const StepText(
          'Personaliza tu experiencia con un avatar que te represente.',
        ),
        const SizedBox(height: 8),
        Material(
          color: OnboardingPalette.on,
          borderRadius: BorderRadius.circular(28),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: AvatarEditor(
              showPreview: false,
              selected: _avatarKey,
              onChanged: (key) => setState(() => _avatarKey = key),
            ),
          ),
        ),
      ],
    ),
    3 => const OnboardingStep(
      step: 3,
      art: AccountsArt(),
      children: [
        StepTitle('Controla tu dinero'),
        StepText(
          'Agrega tus cuentas, billeteras y tarjetas y conoce todo tu dinero '
          'en un solo lugar.',
        ),
      ],
    ),
    4 => const OnboardingStep(
      step: 4,
      art: MovementsArt(),
      children: [
        StepTitle('Registra tus movimientos'),
        StepText(
          'Registra tus ingresos, gastos y transferencias de forma rápida y '
          'sencilla.',
        ),
      ],
    ),
    5 => const OnboardingStep(
      step: 5,
      art: PaymentsArt(),
      children: [
        StepTitle('No olvides tus pagos'),
        StepText(
          'Programa tus pagos recurrentes y recibe recordatorios para evitar '
          'retrasos.',
        ),
      ],
    ),
    6 => const OnboardingStep(
      step: 6,
      art: SpendingArt(),
      children: [
        StepTitle('Organiza y analiza tus gastos'),
        StepText(
          'Usa categorías, presupuestos y estadísticas para entender en qué '
          'gastas y mejorar tus hábitos financieros.',
        ),
      ],
    ),
    CaptureIntroStep.step => const CaptureIntroStep(),
    8 => const OnboardingStep(
      step: 8,
      art: ImportArt(formats: TableFile.formats),
      children: [
        StepTitle('Importa tus datos desde Excel'),
        StepText(
          '¿Ya tienes tus movimientos en Excel? Impórtalos fácilmente a '
          'Hoymoni y sigue gestionando tu dinero.',
        ),
      ],
    ),
    9 => const OnboardingStep(
      step: 9,
      art: BackupArt(),
      children: [
        StepTitle('Copia de seguridad y funciona sin Internet'),
        _Check(
          'Crea copias de seguridad cifradas de tus datos y guárdalas en '
          'Google Drive o en otro lugar seguro.',
        ),
        _Check(
          'Puedes usar Hoymoni sin Internet. Tus datos se guardan en tu '
          'dispositivo.',
        ),
      ],
    ),
    _ => const OnboardingStep(
      step: _lastStep,
      art: SecurityArt(),
      children: [
        StepTitle('Mantén tu información siempre segura'),
        StepText(
          'Protege tu información con un PIN de acceso. Solo tú podrás '
          'entrar a Hoymoni.',
        ),
      ],
    ),
  };

  /// Mientras se activa, siguen los mismos botones.
  bool get _offersCapture =>
      _saving ||
      (ref.read(captureBridgeProvider).isSupported &&
          !ref.read(captureReadyProvider));

  String get _actionsKind => switch (_step) {
    0 => 'start',
    _lastStep => 'pin',
    _accountStep when _accountPending => 'none',
    CaptureIntroStep.step when _offersCapture => 'capture',
    _ => 'nav',
  };

  /// Botones de abajo según el paso.
  Widget _actions() {
    if (_step == 0) {
      return StepNav(nextLabel: 'Comenzar', onNext: _next);
    }
    if (_step == _accountStep) {
      // Sin elegir todavía: los botones están en el paso mismo.
      if (_accountPending) return const SizedBox(height: 50);
      return StepNav(nextLabel: 'Siguiente', onNext: _next, onBack: _back);
    }
    if (_step == CaptureIntroStep.step && _offersCapture) {
      return CaptureIntroActions(
        onActivate: _saving ? null : _activateCapture,
        onLater: _saving ? null : _next,
      );
    }
    if (_step == _lastStep) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            key: const Key('onboarding-create-pin'),
            onPressed: _saving ? null : _createPin,
            icon: const Icon(Icons.lock_outline),
            label: const Text('Crear un PIN'),
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            key: const Key('onboarding-no-pin'),
            onPressed: _saving ? null : _finish,
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(52),
            ),
            child: const Text('Continuar sin PIN'),
          ),
        ],
      );
    }
    return StepNav(nextLabel: 'Siguiente', onNext: _next, onBack: _back);
  }

  @override
  Widget build(BuildContext context) {
    // Al entrar con Google desde el paso de la cuenta, aparecen sus botones.
    final pending =
        ref.watch(accountProvider.select((a) => a.mode)) ==
        AccountMode.undecided;
    ref.watch(captureReadyProvider);
    return PopScope(
      // El gesto de volver retrocede un paso en vez de cerrar la app.
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: OnboardingScene(
        page: _page,
        heroKey: _hero,
        avatar: _avatar,
        spin: _spin,
        onSkip: _step == _lastStep || _saving ? null : _skip,
        footer: Column(
          children: [
            const SizedBox(height: 8),
            StepDots(count: _count, index: _step, page: _page),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                // Solo se funde cuando cambia el tipo de botones, no entre
                // pasos con los mismos "Atrás" y "Siguiente".
                child: KeyedSubtree(
                  key: ValueKey(_actionsKind),
                  child: _actions(),
                ),
              ),
            ),
          ],
        ),
        child: PageView.builder(
          controller: _pages,
          // Sin elegir la cuenta no hay más pasos a los que deslizar.
          itemCount: pending ? _accountStep + 1 : _count,
          onPageChanged: (step) {
            if (!_traveling) _arrive(step);
          },
          itemBuilder: (_, step) => _buildStep(step),
        ),
      ),
    );
  }
}

/// Punto con visto bueno y su texto (paso de copias).
class _Check extends StatelessWidget {
  const _Check(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.check_rounded, color: OnboardingPalette.on),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: OnboardingPalette.on,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/app_lock.dart';
import '../../../app/di.dart';
import '../../../app/home_entrance.dart';
import '../../../app/privacy.dart';
import '../../../app/theme/onboarding_palette.dart';
import '../../../domain/account/account.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../account/presentation/welcome_page.dart';
import '../../capture/presentation/capture_intro.dart';
import '../../privacy/presentation/privacy_tick.dart';
import '../../profile/avatar/avatar_models.dart';
import '../../profile/avatar/avatar_motion.dart';
import '../../profile/presentation/avatar_view.dart';
import '../../security/presentation/security_page.dart';
import 'onboarding_art.dart';
import 'onboarding_features.dart';
import 'onboarding_hero.dart';
import 'onboarding_setup.dart';
import 'onboarding_widgets.dart';

/// Recorrido inicial (D57, D65), después de la presentación de marca: la
/// bienvenida, seis pantallas con lo que hace la app (D110) y la
/// configuración de D95: cuenta de Google, perfil (avatar y nombre), monedas,
/// cuentas y saldos, preferencias (con la captura de SMS, D66) y el PIN. Un
/// mismo avatar acompaña todo el recorrido.
///
/// Se avanza deslizando o con los botones, pero del paso de la cuenta no se
/// pasa sin elegir. "Omitir" lleva a la configuración (monedas) y, en ella,
/// al paso siguiente: lo elegido se guarda al momento, así que omitir nunca
/// deja nada a medias, y todo se completa después desde su apartado.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  static const _accountStep = OnboardingSteps.account;
  static const _avatarStep = OnboardingSteps.avatar;
  static const _firstSetupStep = OnboardingSteps.currency;
  static const _lastStep = OnboardingSteps.pin;
  static const _count = OnboardingSteps.count;

  final _pages = PageController();
  final _hero = GlobalKey<OnboardingHeroState>();

  /// Por dónde va el recorrido, con decimales mientras se desliza.
  final _page = ValueNotifier<double>(0);

  /// Giro del avatar con el dedo, en su paso.
  final _spin = ValueNotifier<double>(0);

  int _step = 0;
  String? _avatarKey;

  /// Cómo quiere que lo llamen; si lo deja vacío, el primer nombre de Google.
  final _name = TextEditingController();
  bool _saving = false;

  /// Cuántas veces se ha pedido ir a un paso con los botones: mientras va en
  /// camino, los pasos intermedios no cuentan.
  int _trips = 0;
  bool _traveling = false;

  @override
  void initState() {
    super.initState();
    _pages.addListener(() => _page.value = _pages.page ?? _page.value);
    // El modelo, listo antes de que se vea.
    unawaited(AvatarModels.warmUp());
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
    _name.dispose();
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
    // En la configuración, "Omitir" pasa al siguiente: lo elegido ya quedó
    // guardado y lo demás se hace después.
    if (_step >= _firstSetupStep) return _goTo(_step + 1);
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
    if (mounted) await _goTo(_firstSetupStep);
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
      final typed = _name.text.trim();
      await ref
          .read(profileRepositoryProvider)
          .completeOnboarding(
            displayName: typed.isEmpty ? user?.firstName : typed,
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
        StepText(
          'Tus cuentas, billeteras y tarjetas en un solo lugar, en la moneda '
          'que sea.',
        ),
      ],
    ),
    _ when step < _accountStep => OnboardingFeatures.step(step),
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
        const SizedBox(height: 16),
        _NameField(_name),
      ],
    ),
    OnboardingSteps.currency => const OnboardingStep(
      step: OnboardingSteps.currency,
      art: CurrencyArt(),
      children: [
        StepTitle('Tus monedas'),
        StepText('Elige tu moneda principal.'),
        SizedBox(height: 8),
        CurrencySetup(),
        SetupLater('Ajustes › Moneda'),
      ],
    ),
    OnboardingSteps.accounts => const OnboardingStep(
      step: OnboardingSteps.accounts,
      art: AccountsArt(),
      children: [
        StepTitle('Tus cuentas y saldos'),
        StepText(
          'Agrega las cuentas y tarjetas que usas y cuánto tienes hoy en '
          'cada una.',
        ),
        SizedBox(height: 8),
        AccountsSetup(),
      ],
    ),
    OnboardingSteps.preferences => const OnboardingStep(
      step: OnboardingSteps.preferences,
      art: CaptureArt(),
      children: [
        StepTitle('Tus preferencias'),
        StepText('Actívalas ahora o cuando quieras.'),
        SizedBox(height: 8),
        PreferencesSetup(),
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

  String get _actionsKind => switch (_step) {
    0 => 'start',
    _lastStep => 'pin',
    _accountStep when _accountPending => 'none',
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

/// "¿Cómo te llamamos?": opcional; vacío, se usa el primer nombre de Google.
class _NameField extends StatelessWidget {
  const _NameField(this.controller);

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('onboarding-name'),
    controller: controller,
    maxLength: 40,
    textCapitalization: TextCapitalization.words,
    textInputAction: TextInputAction.done,
    decoration: const InputDecoration(
      labelText: '¿Cómo te llamamos? (opcional)',
      filled: true,
      fillColor: OnboardingPalette.chosen,
      counterText: '',
    ),
  );
}

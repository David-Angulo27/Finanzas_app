import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/app_lock.dart';
import '../../../app/di.dart';
import '../../../data/io/table_file.dart';
import '../../../domain/account/account.dart';
import '../../account/presentation/welcome_page.dart';
import '../../profile/presentation/avatar_view.dart';
import '../../security/presentation/security_page.dart';
import 'onboarding_art.dart';
import 'onboarding_widgets.dart';

/// Recorrido inicial (D57), después de la presentación de marca: bienvenida,
/// cuenta de Google, avatar, seis pasos que muestran la app y el PIN.
///
/// Se avanza con los botones (no deslizando) para que el paso de la cuenta
/// no se salte sin elegir. "Omitir" lleva al siguiente paso que pide una
/// decisión: la cuenta, si falta, y si no, el PIN. El nombre y la moneda se
/// cambian en Ajustes; con Google se toma su primer nombre.
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  static const _count = 10;
  static const _accountStep = 1;
  static const _lastStep = _count - 1;

  final _pages = PageController();
  int _step = 0;
  String? _avatarKey;
  bool _saving = false;

  /// Prepara las figuras del paso del avatar (ver [_goTo]).
  Timer? _prewarm;

  @override
  void dispose() {
    _prewarm?.cancel();
    _pages.dispose();
    super.dispose();
  }

  bool get _accountPending =>
      ref.read(accountProvider).mode == AccountMode.undecided;

  void _goTo(int step) {
    if (step == _step) return;
    setState(() => _step = step);
    if (MediaQuery.disableAnimationsOf(context)) {
      _pages.jumpToPage(step);
    } else {
      _pages.animateToPage(
        step,
        duration: const Duration(milliseconds: 360),
        curve: Curves.easeOutCubic,
      );
    }
    // El paso del avatar arma 4 figuras a la vez: armadas en el primer cuadro
    // de su deslizamiento, lo trabarían (~55 ms). Se preparan en el paso de la
    // cuenta, cuando ya terminó de aparecer (~620 ms) y nada se mueve.
    if (step == _accountStep) {
      _prewarm?.cancel();
      _prewarm = Timer(
        const Duration(milliseconds: 700),
        () => AvatarEditor.prewarm(_avatarKey),
      );
    }
  }

  void _next() => _goTo(_step + 1);
  void _back() => _goTo(_step - 1);

  Future<void> _skip() async {
    if (_step < _accountStep && _accountPending) return _goTo(_accountStep);
    if (_step == _accountStep && _accountPending) {
      try {
        await ref.read(accountProvider.notifier).continueWithoutAccount();
      } on Object catch (e) {
        if (mounted) _snack('No se pudo guardar: $e');
        return;
      }
    }
    if (mounted) _goTo(_lastStep);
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

  Widget _page(int step) => switch (step) {
    0 => const OnboardingStep(
      children: [
        WelcomeArt(),
        StepTitle('¡Bienvenido a Hoymoni!'),
        StepText(
          'Tu aliado para organizar, controlar y hacer crecer tu dinero de '
          'forma simple y segura.',
        ),
      ],
    ),
    1 => GoogleAccountStep(onDone: () => _goTo(_accountStep + 1)),
    2 => OnboardingStep(
      children: [
        const StepTitle('Elige y modifica tu avatar'),
        const StepText(
          'Personaliza tu experiencia con un avatar que te represente.',
        ),
        const SizedBox(height: 8),
        AvatarEditor(
          showcase: true,
          selected: _avatarKey,
          onChanged: (key) => _avatarKey = key,
        ),
      ],
    ),
    3 => const OnboardingStep(
      children: [
        StepTitle('Controla tu dinero'),
        AccountsArt(),
        StepText(
          'Agrega tus cuentas, billeteras y tarjetas y conoce todo tu dinero '
          'en un solo lugar.',
        ),
      ],
    ),
    4 => const OnboardingStep(
      children: [
        StepTitle('Registra tus movimientos'),
        MovementsArt(),
        StepText(
          'Registra tus ingresos, gastos y transferencias de forma rápida y '
          'sencilla.',
        ),
      ],
    ),
    5 => const OnboardingStep(
      children: [
        StepTitle('No olvides tus pagos'),
        PaymentsArt(),
        StepText(
          'Programa tus pagos recurrentes y recibe recordatorios para evitar '
          'retrasos.',
        ),
      ],
    ),
    6 => const OnboardingStep(
      children: [
        StepTitle('Organiza y analiza tus gastos'),
        SpendingArt(),
        StepText(
          'Usa categorías, presupuestos y estadísticas para entender en qué '
          'gastas y mejorar tus hábitos financieros.',
        ),
      ],
    ),
    7 => const OnboardingStep(
      children: [
        StepTitle('Importa tus datos desde Excel'),
        ImportArt(formats: TableFile.formats),
        StepText(
          '¿Ya tienes tus movimientos en Excel? Impórtalos fácilmente a '
          'Hoymoni y sigue gestionando tu dinero.',
        ),
      ],
    ),
    8 => const OnboardingStep(
      children: [
        StepTitle('Copia de seguridad y funciona sin Internet'),
        BackupArt(),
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
      children: [
        StepTitle('Mantén tu información siempre segura'),
        SecurityArt(),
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
    ref.watch(accountProvider.select((a) => a.mode));
    return PopScope(
      // El gesto de volver retrocede un paso en vez de cerrar la app.
      canPop: _step == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              OnboardingHeader(
                onSkip: _step == _lastStep || _saving ? null : _skip,
              ),
              Expanded(
                child: PageView.builder(
                  controller: _pages,
                  physics: const NeverScrollableScrollPhysics(),
                  itemCount: _count,
                  itemBuilder: (_, step) => _page(step),
                ),
              ),
              const SizedBox(height: 8),
              StepDots(count: _count, index: _step),
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  // Solo se funde cuando cambia el tipo de botones, no
                  // entre pasos con los mismos "Atrás" y "Siguiente".
                  child: KeyedSubtree(
                    key: ValueKey(_actionsKind),
                    child: _actions(),
                  ),
                ),
              ),
            ],
          ),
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
          Icon(Icons.check_rounded, color: theme.colorScheme.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.35,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

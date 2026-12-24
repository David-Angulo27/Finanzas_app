import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/di.dart';
import '../../../app/privacy.dart';
import '../../../app/theme/onboarding_palette.dart';
import '../../../domain/account/account.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../onboarding/presentation/onboarding_art.dart';
import '../../onboarding/presentation/onboarding_hero.dart';
import '../../onboarding/presentation/onboarding_widgets.dart';
import '../../privacy/presentation/privacy_tick.dart';

/// Entrar de nuevo después de cerrar sesión (o si Google revocó la sesión):
/// el mismo paso de Google del recorrido inicial, sin el resto. El router
/// lleva sola al inicio cuando se elige (D56, D57).
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  final _page = ValueNotifier<double>(GoogleAccountStep.step.toDouble());

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => OnboardingScene(
    page: _page,
    avatar: AvatarConfig.parse(
      ref.watch(profileProvider.select((p) => p.value?.avatarKey)),
    ),
    child: const GoogleAccountStep(),
  );
}

/// Paso "Inicia con tu cuenta de Google": Firebase Authentication con
/// Google (real, no simulado) o seguir sin cuenta. La cuenta no sube datos.
/// [onDone] se llama al elegir (en el recorrido, para pasar al siguiente).
class GoogleAccountStep extends ConsumerStatefulWidget {
  const GoogleAccountStep({this.onDone, super.key});

  final VoidCallback? onDone;

  /// Su lugar en el recorrido.
  static const step = OnboardingSteps.account;

  @override
  ConsumerState<GoogleAccountStep> createState() => _GoogleAccountStepState();
}

class _GoogleAccountStepState extends ConsumerState<GoogleAccountStep> {
  bool _busy = false;
  bool _accepted = false;

  Future<void> _run(Future<void> Function() action) async {
    final privacy = ref.read(privacyProvider.notifier);
    if (!ref.read(privacyProvider).accepted && !ref.read(privacyTickProvider)) {
      return _snack(PrivacyTickBox.missing);
    }
    setState(() => _busy = true);
    try {
      // Primero queda la autorización: sin ella no se crea la cuenta (D73).
      if (!ref.read(privacyProvider).accepted) await privacy.accept();
      await action();
      widget.onDone?.call();
    } on AuthException catch (e) {
      _snack(AccountRules.message(e.kind));
    } on Object {
      _snack(AccountRules.message(AuthErrorKind.unknown));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _snack(String? message) {
    if (message == null || !mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final account = ref.watch(accountProvider);
    final controller = ref.read(accountProvider.notifier);
    final user = account.mode == AccountMode.google ? account.user : null;
    // Al aceptarla, la casilla no se va de golpe mientras Google responde.
    final accepted = ref.watch(privacyProvider.select((p) => p.accepted));
    if (!_busy) _accepted = accepted;

    return OnboardingStep(
      step: GoogleAccountStep.step,
      art: const GoogleArt(),
      children: [
        const StepTitle('Inicia con tu cuenta de Google'),
        const StepText(
          'Para entrar de forma segura. También puedes continuar sin cuenta.',
        ),
        if (user != null)
          _Note(icon: Icons.check_circle, text: 'Conectado como ${user.label}.')
        else ...[
          if (!_accepted) ...[
            const PrivacyTickBox(color: OnboardingPalette.on),
            const SizedBox(height: 4),
          ],
          OutlinedButton(
            key: const Key('welcome-google'),
            onPressed: _busy ? null : () => _run(controller.signInWithGoogle),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(54),
              backgroundColor: scheme.surfaceContainerLowest,
              foregroundColor: scheme.onSurface,
              side: BorderSide.none,
              shape: const StadiumBorder(),
            ),
            child: _busy
                ? const SizedBox.square(
                    dimension: 22,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const GoogleMark(),
                        const SizedBox(width: 12),
                        Text(
                          'Continuar con Google',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          if (account.mode != AccountMode.local)
            TextButton(
              key: const Key('welcome-local'),
              onPressed: _busy
                  ? null
                  : () => _run(controller.continueWithoutAccount),
              child: const Text('Continuar sin cuenta'),
            ),
          const _Note(
            icon: Icons.verified_user_outlined,
            text:
                'Google solo te identifica: tus cuentas y movimientos se '
                'quedan guardados en este teléfono.',
          ),
        ],
      ],
    );
  }
}

/// Recuadro translúcido con un ícono y una nota.
class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: OnboardingPalette.on.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(icon, color: OnboardingPalette.on, size: 26),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: OnboardingPalette.on,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/theme/palette.dart';
import '../../../domain/account/account.dart';

/// Bienvenida (D56): entrar con Google o sin cuenta. Se muestra la primera
/// vez y después de cerrar sesión. El router lleva sola a la configuración
/// inicial o al inicio cuando se elige.
class WelcomePage extends ConsumerStatefulWidget {
  const WelcomePage({super.key});

  @override
  ConsumerState<WelcomePage> createState() => _WelcomePageState();
}

class _WelcomePageState extends ConsumerState<WelcomePage> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on AuthException catch (e) {
      final message = AccountRules.message(e.kind);
      if (message != null && mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(AccountRules.message(AuthErrorKind.unknown)!),
            ),
          );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final controller = ref.read(accountProvider.notifier);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) => SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: constraints.maxHeight - 32,
              ),
              child: IntrinsicHeight(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Spacer(),
                    Center(
                      child: Container(
                        width: 96,
                        height: 96,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: AppPalette.night,
                          borderRadius: BorderRadius.circular(26),
                        ),
                        child: Image.asset(
                          'assets/brand/logo.png',
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    Text(
                      'Hoymoni',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.displaySmall?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Tus finanzas claras, en tu teléfono.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: muted,
                      ),
                    ),
                    const Spacer(),
                    const SizedBox(height: 32),
                    if (_busy)
                      const Padding(
                        padding: EdgeInsets.only(bottom: 16),
                        child: Center(child: CircularProgressIndicator()),
                      ),
                    FilledButton.icon(
                      key: const Key('welcome-google'),
                      onPressed: _busy
                          ? null
                          : () => _run(controller.signInWithGoogle),
                      icon: const Icon(Icons.account_circle_outlined),
                      label: const Text('Continuar con Google'),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(
                      key: const Key('welcome-local'),
                      onPressed: _busy
                          ? null
                          : () => _run(controller.continueWithoutAccount),
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                      child: const Text('Continuar sin cuenta'),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.lock_outline, size: 18, color: muted),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tus movimientos y cuentas se guardan solo en este '
                            'teléfono. Google solo sirve para identificarte: '
                            'no se sube nada a internet.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

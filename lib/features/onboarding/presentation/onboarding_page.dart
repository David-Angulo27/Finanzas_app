import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/di.dart';
import '../../../core/money/currency.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../profile/presentation/avatar_view.dart';

/// Configuración inicial. Nada es obligatorio: "Omitir por ahora" deja todo
/// con valores por defecto y se puede completar después en Ajustes.
///
/// Cuentas, efectivo, tarjetas, deudas y categorías se agregarán a este flujo
/// cuando existan sus módulos (Fases 2, 3 y 7).
class OnboardingPage extends ConsumerStatefulWidget {
  const OnboardingPage({super.key});

  @override
  ConsumerState<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends ConsumerState<OnboardingPage> {
  final _nameController = TextEditingController();
  String _avatarKey = AvatarConfig.defaults.key;
  String _currencyCode = Currencies.cop.code;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    // Si entró con Google, se propone su primer nombre (se puede cambiar).
    _nameController.text = ref.read(accountProvider).user?.firstName ?? '';
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _finish({required bool skip}) async {
    setState(() => _saving = true);
    try {
      await ref
          .read(profileRepositoryProvider)
          .completeOnboarding(
            displayName: skip ? null : _nameController.text,
            avatarKey: skip ? null : _avatarKey,
            mainCurrencyCode: skip ? null : _currencyCode,
          );
      // La navegación ocurre sola: el router observa el perfil.
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('No se pudo guardar: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Image.asset(
                'assets/brand/logo.png',
                width: 56,
                height: 56,
                excludeFromSemantics: true,
              ),
            ),
            const SizedBox(height: 16),
            Text('Bienvenido a Hoymoni', style: theme.textTheme.headlineMedium),
            const SizedBox(height: 8),
            Text(
              'Configura lo básico. Todo es opcional y puedes cambiarlo '
              'después en Ajustes.',
              style: theme.textTheme.bodyLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 32),
            TextField(
              controller: _nameController,
              maxLength: 60,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: '¿Cómo te llamas?',
                hintText: 'Tu nombre',
              ),
            ),
            const SizedBox(height: 16),
            Text('Crea tu avatar', style: theme.textTheme.titleMedium),
            const SizedBox(height: 12),
            AvatarEditor(
              selected: _avatarKey,
              onChanged: (key) => _avatarKey = key,
            ),
            const SizedBox(height: 24),
            DropdownButtonFormField<String>(
              isExpanded: true,
              initialValue: _currencyCode,
              decoration: const InputDecoration(labelText: 'Moneda principal'),
              items: [
                for (final c in Currencies.all)
                  DropdownMenuItem(
                    value: c.code,
                    child: Text(
                      '${c.code} — ${c.name}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (code) {
                if (code != null) setState(() => _currencyCode = code);
              },
            ),
          ],
        ),
      ),
      // Los botones quedan siempre a la vista, aunque el formulario (con
      // el editor del avatar) sea más alto que la pantalla.
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FilledButton(
                onPressed: _saving ? null : () => _finish(skip: false),
                child: const Text('Empezar'),
              ),
              TextButton(
                onPressed: _saving ? null : () => _finish(skip: true),
                child: const Text('Omitir por ahora'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

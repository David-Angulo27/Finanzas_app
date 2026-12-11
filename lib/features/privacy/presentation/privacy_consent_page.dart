import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/privacy.dart';
import '../../../domain/privacy/privacy_policy.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../account/presentation/erase_data.dart';
import '../../backup/presentation/backup_page.dart';
import 'privacy_policy_page.dart';
import 'privacy_tick.dart';

/// Pide aceptar la política a quien ya usaba la app, o cuando cambia (D73).
/// Sin aceptarla no se sigue, pero se puede hacer una copia o borrar todo.
/// El router la pone y la quita solo.
class PrivacyConsentPage extends ConsumerWidget {
  const PrivacyConsentPage({super.key});

  Future<void> _accept(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(privacyProvider.notifier).accept();
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  void _backup(BuildContext context) => unawaited(
    Navigator.of(
      context,
      rootNavigator: true,
    ).push(MaterialPageRoute<void>(builder: (_) => const BackupPage())),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final ticked = ref.watch(privacyTickProvider);
    final changed = ref.watch(privacyProvider).consent != null;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 32, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(
                Icons.privacy_tip_outlined,
                size: 56,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(height: 16),
              Semantics(
                header: true,
                child: Text(
                  changed
                      ? 'Cambió la Política de privacidad'
                      : 'Tu privacidad en Hoymoni',
                  style: theme.textTheme.headlineSmall,
                  textAlign: TextAlign.center,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                changed
                    ? 'Revisa qué cambió y acéptala para seguir.'
                    : 'Esto es lo esencial. Acepta la política para seguir.',
                style: theme.textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              PrivacySummary(
                items: changed && PrivacyPolicy.changes.isNotEmpty
                    ? PrivacyPolicy.changes
                    : PrivacyPolicy.summary,
              ),
              const SizedBox(height: 12),
              const PrivacyTickBox(),
              const SizedBox(height: 12),
              FilledButton(
                key: const Key('privacy-accept'),
                onPressed: ticked
                    ? () => unawaited(_accept(context, ref))
                    : null,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: const Text('Aceptar y continuar'),
              ),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 16),
              Text('¿No estás de acuerdo?', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(
                'Sin aceptarla no puedes seguir usando la app, pero puedes '
                'llevarte tus datos o borrarlos.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 8),
              ListTile(
                key: const Key('privacy-backup'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.backup_outlined),
                title: const Text('Hacer una copia de mis datos'),
                onTap: () => _backup(context),
              ),
              EraseDataSection(
                padding: EdgeInsets.zero,
                onBackup: () => _backup(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

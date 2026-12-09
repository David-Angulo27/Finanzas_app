import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/data_erase.dart';
import '../../../app/router.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/account/account.dart';
import '../../../shared/widgets/dialogs.dart';

/// Ajustes › Borrar (D60): eliminar la cuenta (solo si entró con Google) y
/// borrar todos los datos de este teléfono.
class EraseDataSection extends ConsumerWidget {
  const EraseDataSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider);
    final hasAccount =
        account.mode == AccountMode.google && account.user != null;
    final error = Theme.of(context).colorScheme.error;
    return Column(
      children: [
        if (hasAccount)
          ListTile(
            key: const Key('erase-account'),
            leading: Icon(Icons.person_remove_outlined, color: error),
            title: Text('Eliminar mi cuenta', style: TextStyle(color: error)),
            subtitle: const Text(
              'Elimina tu cuenta de Hoymoni y todos los datos de este '
              'teléfono.',
            ),
            onTap: () => unawaited(_erase(context, ref, deleteAccount: true)),
          ),
        ListTile(
          key: const Key('erase-data'),
          leading: Icon(Icons.delete_forever_outlined, color: error),
          title: Text('Borrar todos mis datos', style: TextStyle(color: error)),
          subtitle: Text(
            hasAccount
                ? 'Deja la app como recién instalada. Tu cuenta no se elimina.'
                : 'Deja la app como recién instalada.',
          ),
          onTap: () => unawaited(_erase(context, ref, deleteAccount: false)),
        ),
      ],
    );
  }

  Future<void> _erase(
    BuildContext context,
    WidgetRef ref, {
    required bool deleteAccount,
  }) async {
    final choice = await showSoftDialog<_Choice>(
      context: context,
      builder: (_) => _EraseDialog(deleteAccount: deleteAccount),
    );
    if (!context.mounted) return;
    switch (choice) {
      case _Choice.backupFirst:
        context.go(Routes.backups);
      case _Choice.erase:
        final container = ProviderScope.containerOf(context, listen: false);
        final messenger = ScaffoldMessenger.of(context);
        try {
          await eraseAllData(container, deleteAccount: deleteAccount);
        } on AuthException catch (e) {
          final message = AccountRules.deleteMessage(e.kind);
          if (message != null) {
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(message)));
          }
        } on Object catch (e) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text('No se pudo borrar todo: ${errorMessage(e)}'),
              ),
            );
        }
      case null:
        break;
    }
  }
}

enum _Choice { backupFirst, erase }

/// Confirmación fuerte: hay que escribir BORRAR.
class _EraseDialog extends StatefulWidget {
  const _EraseDialog({required this.deleteAccount});

  final bool deleteAccount;

  @override
  State<_EraseDialog> createState() => _EraseDialogState();
}

class _EraseDialogState extends State<_EraseDialog> {
  static const _word = 'BORRAR';
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _confirmed => _controller.text.trim().toUpperCase() == _word;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final account = widget.deleteAccount;
    return AlertDialog(
      title: Text(
        account ? '¿Eliminar tu cuenta?' : '¿Borrar todos tus datos?',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              [
                if (account)
                  'Se elimina tu cuenta de Hoymoni en Google. Puede pedirte '
                      'confirmar la cuenta y necesita internet.\n',
                'Se borran de este teléfono tus cuentas, movimientos, '
                    'tarjetas, presupuestos, comprobantes, PIN y ajustes. '
                    'No se puede deshacer.\n',
                'Las copias que guardaste en Drive o en otra carpeta no se '
                    'tocan: con una puedes recuperar tus datos.',
              ].join('\n'),
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('erase-confirm-field'),
              controller: _controller,
              autocorrect: false,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                labelText: 'Escribe $_word para confirmar',
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const Key('erase-backup-first'),
          onPressed: () => Navigator.of(context).pop(_Choice.backupFirst),
          child: const Text('Hacer copia primero'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('erase-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _confirmed
              ? () => Navigator.of(context).pop(_Choice.erase)
              : null,
          child: Text(account ? 'Eliminar cuenta' : 'Borrar todo'),
        ),
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../app/app_lock.dart';
import '../../../app/data_erase.dart';
import '../../../app/drive_backup.dart';
import '../../../app/router.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/account/account.dart';
import '../../../domain/backup/drive_backup.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../security/presentation/security_page.dart';

/// Ajustes › Privacidad y seguridad (D60, D73): eliminar la cuenta (solo si entró con Google) y
/// borrar todos los datos de este teléfono.
class EraseDataSection extends ConsumerWidget {
  const EraseDataSection({this.padding, this.onBackup, super.key});

  final EdgeInsetsGeometry? padding;

  /// Qué hacer con "Hacer copia primero" donde no se puede ir a Ajustes.
  final VoidCallback? onBackup;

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
            contentPadding: padding,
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
          contentPadding: padding,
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
    final drive =
        (await ref.read(driveBackupRepositoryProvider).load()).isEnabled;
    if (!context.mounted) return;
    final choice = await showSoftDialog<_Choice>(
      context: context,
      builder: (_) =>
          _EraseDialog(deleteAccount: deleteAccount, hasDriveCopies: drive),
    );
    if (!context.mounted) return;
    switch (choice) {
      case _Choice.backupFirst:
        (onBackup ?? () => context.go(Routes.backups))();
      case _Choice.erase || _Choice.eraseWithDrive:
        // Que no lo haga alguien con el teléfono prestado (D73).
        if (ref.read(appLockProvider).settings.pinEnabled &&
            !await checkCurrentPin(context)) {
          return;
        }
        if (!context.mounted) return;
        final container = ProviderScope.containerOf(context, listen: false);
        final messenger = ScaffoldMessenger.of(context);
        try {
          await eraseAllData(
            container,
            deleteAccount: deleteAccount,
            deleteDriveCopies: choice == _Choice.eraseWithDrive,
          );
        } on AuthException catch (e) {
          final message = AccountRules.deleteMessage(e.kind);
          if (message != null) {
            messenger
              ..hideCurrentSnackBar()
              ..showSnackBar(SnackBar(content: Text(message)));
          }
        } on DriveException catch (e) {
          messenger
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(
                  'No se borró nada, porque no se pudieron borrar tus copias '
                  'de Drive. ${e.message}',
                ),
              ),
            );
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

enum _Choice { backupFirst, erase, eraseWithDrive }

/// Confirmación fuerte: hay que escribir BORRAR.
class _EraseDialog extends StatefulWidget {
  const _EraseDialog({
    required this.deleteAccount,
    required this.hasDriveCopies,
  });

  final bool deleteAccount;

  /// Tiene activas las copias automáticas en Drive: se ofrece borrarlas.
  final bool hasDriveCopies;

  @override
  State<_EraseDialog> createState() => _EraseDialogState();
}

class _EraseDialogState extends State<_EraseDialog> {
  static const _word = 'BORRAR';
  final _controller = TextEditingController();
  bool _deleteDrive = false;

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
                  'En internet: se elimina tu cuenta de Hoymoni (nombre, '
                      'correo e identificador). Tu cuenta de Google sigue '
                      'igual.\n',
                'En este teléfono: se borran tus cuentas, movimientos, '
                    'tarjetas, presupuestos, comprobantes, PIN y ajustes. '
                    'Solo están aquí: no se puede deshacer.\n',
                'Las copias que guardaste tú en Drive o en otra carpeta no se '
                    'tocan: con una puedes recuperar tus datos.',
                if (widget.hasDriveCopies)
                  '\nLas copias automáticas en Drive se desactivan y se quita '
                      'el acceso de Hoymoni a tu Drive.',
              ].join('\n'),
            ),
            if (widget.hasDriveCopies)
              CheckboxListTile(
                key: const Key('erase-drive-copies'),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text(
                  'Borrar también mis copias automáticas de Drive',
                ),
                value: _deleteDrive,
                onChanged: (v) => setState(() => _deleteDrive = v ?? false),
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
              ? () => Navigator.of(context)
                    .pop(_deleteDrive ? _Choice.eraseWithDrive : _Choice.erase)
              : null,
          child: Text(account ? 'Eliminar cuenta' : 'Borrar todo'),
        ),
      ],
    );
  }
}

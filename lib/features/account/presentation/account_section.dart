import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/account.dart';
import '../../../domain/account/account.dart';
import '../../../shared/widgets/dialogs.dart';

/// Ajustes › Cuenta (D56): la cuenta de Google con la que entró, cerrar
/// sesión (sin borrar datos) o iniciar sesión si entró sin cuenta.
class AccountSection extends ConsumerWidget {
  const AccountSection({super.key});

  Future<void> _signIn(BuildContext context, WidgetRef ref) async {
    try {
      await ref.read(accountProvider.notifier).signInWithGoogle();
    } on AuthException catch (e) {
      final message = AccountRules.message(e.kind);
      if (message != null && context.mounted) {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text(message)));
      }
    }
  }

  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final ok = await confirmAction(
      context,
      title: '¿Cerrar sesión?',
      message:
          'Tus datos se quedan en este teléfono: cuentas, movimientos y '
          'todo lo demás. Volverás a la pantalla de bienvenida.',
      confirmLabel: 'Cerrar sesión',
    );
    if (!ok || !context.mounted) return;
    try {
      await ref.read(accountProvider.notifier).signOut();
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final account = ref.watch(accountProvider);
    final user = account.user;
    if (account.mode != AccountMode.google || user == null) {
      return ListTile(
        key: const Key('account-sign-in'),
        leading: const Icon(Icons.account_circle_outlined),
        title: const Text('Sin cuenta'),
        subtitle: const Text(
          'Inicia sesión con Google para identificarte. Tus datos siguen '
          'solo en este teléfono.',
        ),
        isThreeLine: true,
        trailing: const Icon(Icons.login),
        onTap: () => unawaited(_signIn(context, ref)),
      );
    }
    return ListTile(
      key: const Key('account-google'),
      leading: const Icon(Icons.account_circle),
      title: Text(user.label),
      subtitle: Text(user.email ?? 'Cuenta de Google'),
      trailing: TextButton(
        key: const Key('account-sign-out'),
        onPressed: () => unawaited(_signOut(context, ref)),
        child: const Text('Cerrar sesión'),
      ),
    );
  }
}

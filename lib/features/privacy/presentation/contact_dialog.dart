import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/privacy/legal_info.dart';

/// Ajustes › Privacidad y seguridad › Contacto (D73).
Future<void> showContact(BuildContext context) => showSoftDialog<void>(
  context: context,
  builder: (_) => const _ContactDialog(),
);

class _ContactDialog extends ConsumerWidget {
  const _ContactDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Se usan después de cerrar el diálogo.
    final messenger = ScaffoldMessenger.of(context);
    final links = ref.read(externalLinksProvider);

    Future<void> copy(String message) async {
      await Clipboard.setData(const ClipboardData(text: LegalInfo.email));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(message)));
    }

    Future<void> write() async {
      final opened = await links.mail(
        LegalInfo.email,
        subject: 'Privacidad en ${LegalInfo.app}',
      );
      if (!opened) await copy('No hay app de correo: copiamos la dirección.');
    }

    return AlertDialog(
      title: const Text('Contacto'),
      content: const SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Escríbenos si tienes preguntas, consultas o reclamos sobre tus '
              'datos.',
            ),
            SizedBox(height: 16),
            SelectableText(
              '${LegalInfo.responsible}\n'
              '${LegalInfo.email}\n'
              '${LegalInfo.phone}\n'
              '${LegalInfo.address}, ${LegalInfo.city}, Colombia',
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () {
            Navigator.of(context).pop();
            unawaited(copy('Correo copiado.'));
          },
          child: const Text('Copiar correo'),
        ),
        FilledButton(
          onPressed: () {
            Navigator.of(context).pop();
            unawaited(write());
          },
          child: const Text('Escribir'),
        ),
      ],
    );
  }
}

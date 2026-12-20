import 'package:material_ui/material_ui.dart';

import '../../app/theme/soft_transitions.dart';
import '../../domain/errors.dart';

/// Pide confirmación. Devuelve `true` solo si el usuario confirma.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  String cancelLabel = 'Cancelar',
  bool destructive = false,
}) async {
  final scheme = Theme.of(context).colorScheme;
  final result = await showSoftDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(cancelLabel),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(
                  backgroundColor: scheme.error,
                  foregroundColor: scheme.onError,
                )
              : null,
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result ?? false;
}

/// Explicación breve con un solo botón.
Future<void> showInfoDialog(
  BuildContext context, {
  required String title,
  required String message,
}) => showSoftDialog<void>(
  context: context,
  builder: (context) => AlertDialog(
    title: Text(title),
    content: Text(message),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Entendido'),
      ),
    ],
  ),
);

/// Mensaje legible para un error: los de dominio ya están redactados para el
/// usuario; el resto se muestra de forma genérica.
String errorMessage(Object error) => switch (error) {
  DomainException(:final message) => message,
  _ => 'Ocurrió un error inesperado: $error',
};

void showErrorSnack(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(errorMessage(error))));
}

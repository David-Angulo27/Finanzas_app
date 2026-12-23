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
/// usuario; el resto, con un resumen corto. El detalle técnico nunca se
/// muestra (puede ser largo y decir cosas internas); al registro del teléfono
/// solo va su tipo.
String errorMessage(Object error) {
  if (error case DomainException(:final message)) return message;
  debugPrint('Error inesperado: ${error.runtimeType}');
  return unexpectedErrorMessage;
}

/// Lo que se ve cuando algo falla sin un mensaje propio.
const unexpectedErrorMessage = 'Algo salió mal. Inténtalo de nuevo.';

void showErrorSnack(BuildContext context, Object error) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(errorMessage(error))));
}

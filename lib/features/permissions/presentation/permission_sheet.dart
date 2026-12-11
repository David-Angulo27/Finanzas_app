import 'package:material_ui/material_ui.dart';

import '../../../app/theme/soft_transitions.dart';
import '../permission_texts.dart';

/// Explica un permiso ANTES de que el teléfono lo pida (D72). Devuelve `true`
/// solo si se toca el botón que sigue adelante: "Ahora no", tocar afuera o
/// volver atrás nunca cuentan como aceptar.
Future<bool> showPermissionSheet(
  BuildContext context,
  PermissionText text,
) async =>
    await _show<bool>(
      context,
      text,
      (context) => [
        FilledButton(
          key: const Key('permission-continue'),
          onPressed: () => Navigator.of(context).pop(true),
          style: _size,
          child: Text(text.action),
        ),
        const SizedBox(height: 8),
        TextButton(
          key: const Key('permission-later'),
          onPressed: () => Navigator.of(context).pop(false),
          style: _size,
          child: const Text('Ahora no'),
        ),
      ],
    ) ??
    false;

/// La misma explicación, sin pedir nada.
Future<void> showPermissionInfo(BuildContext context, PermissionText text) =>
    _show<void>(
      context,
      text,
      (context) => [
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          style: _size,
          child: const Text('Entendido'),
        ),
      ],
    );

final _size = ButtonStyle(
  minimumSize: WidgetStateProperty.all(const Size.fromHeight(52)),
);

Future<T?> _show<T>(
  BuildContext context,
  PermissionText text,
  List<Widget> Function(BuildContext) actions,
) => showSoftSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (context) => _PermissionSheet(text, actions(context)),
);

class _PermissionSheet extends StatelessWidget {
  const _PermissionSheet(this.text, this.actions);

  final PermissionText text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return SafeArea(
      top: false,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Los botones quedan siempre a la vista, con cualquier letra.
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: CircleAvatar(
                      radius: 32,
                      backgroundColor: scheme.primaryContainer,
                      foregroundColor: scheme.onPrimaryContainer,
                      child: Icon(text.icon, size: 32),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(
                      text.title,
                      style: theme.textTheme.titleLarge,
                      textAlign: TextAlign.center,
                    ),
                  ),
                  const SizedBox(height: 20),
                  _Part('Para qué', text.purpose),
                  if (text.limits case final limits?)
                    _Part('Qué no hace', limits),
                  if (text.refusal case final refusal?)
                    _Part('Si no aceptas', refusal),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: actions,
            ),
          ),
        ],
      ),
    );
  }
}

class _Part extends StatelessWidget {
  const _Part(this.title, this.text);

  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final styles = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: styles.titleSmall),
          const SizedBox(height: 2),
          Text(text, style: styles.bodyMedium),
        ],
      ),
    );
  }
}

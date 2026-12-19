import 'package:material_ui/material_ui.dart';

import '../permission_texts.dart';

/// Aviso destacado que exige Google Play ANTES de pedir un permiso delicado o
/// de subir algo (D76). Devuelve `true` solo si se toca "Aceptar": "Ahora no"
/// o volver atrás nunca cuentan como aceptar.
Future<bool> showDisclosure(BuildContext context, Disclosure text) async =>
    await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _DisclosurePage(text),
      ),
    ) ??
    false;

/// El mismo aviso, sin pedir nada.
Future<void> showDisclosureInfo(BuildContext context, Disclosure text) =>
    Navigator.of(context, rootNavigator: true).push<void>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _DisclosurePage(text, asks: false),
      ),
    );

class _DisclosurePage extends StatelessWidget {
  const _DisclosurePage(this.text, {this.asks = true});

  final Disclosure text;
  final bool asks;

  static final _size = ButtonStyle(
    minimumSize: WidgetStateProperty.all(const Size.fromHeight(52)),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Con su propio mensajero: un mensaje de la pantalla anterior no puede
    // tapar los botones.
    return ScaffoldMessenger(
      child: Scaffold(
        body: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 32, 24, 16),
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
                          style: theme.textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                        ),
                      ),
                      const SizedBox(height: 20),
                      for (final (title, body) in text.parts)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(title, style: theme.textTheme.titleSmall),
                              const SizedBox(height: 2),
                              Text(body, style: theme.textTheme.bodyMedium),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              // Los botones quedan siempre a la vista, con cualquier letra.
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (asks) ...[
                      FilledButton(
                        key: const Key('disclosure-accept'),
                        onPressed: () => Navigator.of(context).pop(true),
                        style: _size,
                        child: Text(text.accept),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        key: const Key('disclosure-later'),
                        onPressed: () => Navigator.of(context).pop(false),
                        style: _size,
                        child: const Text('Ahora no'),
                      ),
                    ] else
                      FilledButton(
                        onPressed: () => Navigator.of(context).pop(),
                        style: _size,
                        child: const Text('Entendido'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

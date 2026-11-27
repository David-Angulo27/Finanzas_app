import 'package:material_ui/material_ui.dart';

/// Panel inferior con campos desplazables y acciones FIJAS al pie: el botón
/// principal siempre queda visible sobre el teclado.
class SheetForm extends StatelessWidget {
  const SheetForm({
    required this.children,
    required this.footer,
    this.error,
    super.key,
  });

  final List<Widget> children;
  final Widget footer;

  /// Mensaje de error junto a las acciones (visible aunque el teclado esté
  /// abierto).
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: children,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                footer,
              ],
            ),
          ),
        ],
      ),
    );
  }
}

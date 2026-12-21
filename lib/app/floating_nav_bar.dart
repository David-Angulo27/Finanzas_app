import 'dart:ui' show ImageFilter;

import 'package:material_ui/material_ui.dart';

import 'theme/app_shapes.dart';

/// Un destino de [FloatingNavBar].
typedef NavItem = ({IconData icon, IconData selectedIcon, String label});

/// Barra inferior en forma de isla flotante (D62): redondeada, de vidrio (el
/// contenido pasa difuminado por detrás, D80) y con sombra suave. La pastilla
/// verde se desliza hasta la pestaña activa.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    required this.items,
    required this.selectedIndex,
    required this.onSelected,
    super.key,
  });

  final List<NavItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const _height = 64.0;
  static const _inset = 6.0;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final still = MediaQuery.disableAnimationsOf(context);
    const radius = BorderRadius.all(Radius.circular(AppRadii.pill));

    return SafeArea(
      top: false,
      minimum: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: softShadow(context),
          ),
          child: ClipRRect(
            borderRadius: radius,
            // En grupo con la barra de arriba (BackdropGroup en el shell).
            child: BackdropFilter.grouped(
              filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
              child: Material(
                color: (dark ? scheme.surfaceContainer : scheme.surface)
                    .withValues(alpha: 0.8),
                shape: RoundedRectangleBorder(
                  borderRadius: radius,
                  side: dark
                      ? BorderSide(color: scheme.outlineVariant, width: 0.5)
                      : BorderSide(
                          color: scheme.surface.withValues(alpha: 0.6),
                        ),
                ),
                child: SizedBox(
                  height: _height,
                  child: Padding(
                    padding: const EdgeInsets.all(_inset),
                    child: Stack(
                      children: [
                        AnimatedAlign(
                          duration: still ? Duration.zero : AppMotion.duration,
                          curve: AppMotion.curve,
                          alignment: Alignment(
                            items.length < 2
                                ? 0
                                : -1 + 2 * selectedIndex / (items.length - 1),
                            0,
                          ),
                          child: FractionallySizedBox(
                            widthFactor: 1 / items.length,
                            heightFactor: 1,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: scheme.primaryContainer,
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                        ),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (final (i, item) in items.indexed)
                              Expanded(
                                child: _NavButton(
                                  item: item,
                                  selected: i == selectedIndex,
                                  position:
                                      'Pestaña ${i + 1} de '
                                      '${items.length}',
                                  onTap: () => onSelected(i),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavButton extends StatelessWidget {
  const _NavButton({
    required this.item,
    required this.selected,
    required this.position,
    required this.onTap,
  });

  final NavItem item;
  final bool selected;

  /// Para el lector de pantalla: "Pestaña 1 de 5".
  final String position;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = selected
        ? scheme.onPrimaryContainer
        : scheme.onSurfaceVariant;
    final still = MediaQuery.disableAnimationsOf(context);
    return MergeSemantics(
      child: Semantics(
        button: true,
        selected: selected,
        hint: position,
        child: InkWell(
          customBorder: const StadiumBorder(),
          highlightColor: Colors.transparent,
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedSwitcher(
                duration: still
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                child: Icon(
                  selected ? item.selectedIcon : item.icon,
                  key: ValueKey(selected),
                  color: color,
                ),
              ),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: MediaQuery.withClampedTextScaling(
                    maxScaleFactor: 1.3,
                    child: Text(
                      item.label,
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.2,
                        fontWeight: selected
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

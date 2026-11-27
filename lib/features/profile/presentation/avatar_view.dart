import 'package:material_ui/material_ui.dart';

import '../avatar_catalog.dart';

/// Muestra el avatar del usuario. Si no hay avatar, muestra la inicial del
/// nombre; si tampoco hay nombre, el avatar por defecto.
class AvatarView extends StatelessWidget {
  const AvatarView({
    required this.avatarKey,
    this.displayName,
    this.radius = 24,
    super.key,
  });

  final String? avatarKey;
  final String? displayName;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final emoji = AvatarCatalog.emojiFor(avatarKey);
    final initial = (displayName?.isNotEmpty ?? false)
        ? displayName!.characters.first.toUpperCase()
        : null;

    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      child: Text(
        emoji ?? initial ?? AvatarCatalog.emojiFor(AvatarCatalog.fallback)!,
        style: TextStyle(fontSize: radius * (emoji != null ? 1.0 : 0.8)),
      ),
    );
  }
}

/// Cuadrícula para elegir avatar.
class AvatarPicker extends StatelessWidget {
  const AvatarPicker({
    required this.selected,
    required this.onSelected,
    super.key,
  });

  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final key in AvatarCatalog.builtIn)
          Semantics(
            button: true,
            selected: key == selected,
            label: 'Avatar ${AvatarCatalog.emojiFor(key)}',
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () => onSelected(key),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    width: 3,
                    color: key == selected
                        ? scheme.primary
                        : Colors.transparent,
                  ),
                ),
                child: AvatarView(avatarKey: key, radius: 24),
              ),
            ),
          ),
      ],
    );
  }
}

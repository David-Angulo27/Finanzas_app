import 'package:material_ui/material_ui.dart';

import '../../../app/theme/avatar_palette.dart';
import '../../../app/theme/palette.dart';
import '../../../domain/profile/avatar_config.dart';
import '../avatar/avatar_3d.dart';

/// Muestra el avatar del usuario en un círculo, del pecho hacia arriba
/// (D65). Quien no ha elegido ve la inicial de su nombre o, sin nombre, el
/// avatar por defecto.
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
    final initial = displayName?.characters.firstOrNull?.toUpperCase();
    if (avatarKey == null && initial != null) {
      return CircleAvatar(
        radius: radius,
        backgroundColor: scheme.primaryContainer,
        foregroundColor: scheme.onPrimaryContainer,
        child: Text(initial, style: TextStyle(fontSize: radius * 0.8)),
      );
    }
    return Semantics(
      label: 'Avatar',
      image: true,
      excludeSemantics: true,
      child: RepaintBoundary(
        child: ClipOval(
          child: ColoredBox(
            color: scheme.primaryContainer,
            child: SizedBox.square(
              dimension: radius * 2,
              child: Avatar3d(config: AvatarConfig.parse(avatarKey)),
            ),
          ),
        ),
      ),
    );
  }
}

/// Editor del avatar: vista previa grande (se gira arrastrando), personaje y
/// tres filas de colores. La ropa no se elige.
class AvatarEditor extends StatefulWidget {
  const AvatarEditor({
    required this.selected,
    required this.onChanged,
    this.showPreview = true,
    super.key,
  });

  /// Clave guardada; sin ninguna, se parte del avatar por defecto.
  final String? selected;
  final ValueChanged<String> onChanged;

  /// El recorrido inicial muestra el avatar aparte, de cuerpo completo.
  final bool showPreview;

  @override
  State<AvatarEditor> createState() => _AvatarEditorState();
}

class _AvatarEditorState extends State<AvatarEditor> {
  late AvatarConfig _config = AvatarConfig.parse(widget.selected);
  double _yaw = AvatarPose.defaultYaw;

  @override
  void didUpdateWidget(AvatarEditor old) {
    super.didUpdateWidget(old);
    if (old.selected != widget.selected) {
      _config = AvatarConfig.parse(widget.selected);
    }
  }

  void _set(AvatarConfig config) {
    setState(() => _config = config);
    widget.onChanged(config.key);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showPreview) ...[
          Center(
            child: Semantics(
              label: 'Vista previa del avatar. Arrastra para girarlo.',
              image: true,
              excludeSemantics: true,
              child: GestureDetector(
                key: const Key('avatar-preview'),
                onHorizontalDragUpdate: (d) => setState(
                  () => _yaw = (_yaw + d.delta.dx * 0.012).clamp(-1.4, 1.4),
                ),
                onDoubleTap: () => setState(() => _yaw = AvatarPose.defaultYaw),
                child: ClipOval(
                  child: ColoredBox(
                    color: theme.colorScheme.primaryContainer,
                    child: SizedBox.square(
                      dimension: 168,
                      child: Avatar3d(
                        config: _config,
                        pose: AvatarPose(yaw: _yaw),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        Text('Personaje', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final style in AvatarStyle.values)
              Expanded(
                child: _StyleOption(
                  config: _config.style == style
                      ? _config
                      : _config.withStyle(style),
                  selected: _config.style == style,
                  onTap: () {
                    if (_config.style != style) _set(_config.withStyle(style));
                  },
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        _SwatchRow(
          title: 'Piel',
          colors: AvatarPalette.skin,
          labels: AvatarPalette.skinLabels,
          selected: _config.skinTone,
          onSelected: (i) => _set(_config.copyWith(skinTone: i)),
        ),
        _SwatchRow(
          title: 'Cabello',
          colors: AvatarPalette.hair,
          labels: AvatarPalette.hairLabels,
          selected: _config.hairColor,
          onSelected: (i) => _set(_config.copyWith(hairColor: i)),
        ),
        _SwatchRow(
          title: 'Ojos',
          colors: AvatarPalette.eyes,
          labels: AvatarPalette.eyeLabels,
          selected: _config.eyeColor,
          onSelected: (i) => _set(_config.copyWith(eyeColor: i)),
        ),
      ],
    );
  }
}

class _StyleOption extends StatelessWidget {
  const _StyleOption({
    required this.config,
    required this.selected,
    required this.onTap,
  });

  final AvatarConfig config;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Personaje: ${config.style.label.toLowerCase()}',
      excludeSemantics: true,
      child: InkWell(
        key: Key('avatar-style-${config.style.code}'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            children: [
              Container(
                width: 60,
                height: 60,
                decoration: BoxDecoration(
                  color: selected
                      ? scheme.primaryContainer
                      : scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    width: 2,
                    color: selected ? scheme.primary : Colors.transparent,
                  ),
                ),
                // Recortado al recuadro: si no, el busto se sale y tapa el
                // nombre.
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: RepaintBoundary(child: Avatar3d(config: config)),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                config.style.label,
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.labelMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila de 5 colores para elegir uno. Cada muestra tiene nombre para el
/// lector de pantalla y una zona táctil de 48 dp.
class _SwatchRow extends StatelessWidget {
  const _SwatchRow({
    required this.title,
    required this.colors,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final String title;
  final List<Color> colors;
  final List<String> labels;
  final int selected;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(title, style: Theme.of(context).textTheme.labelLarge),
          ),
          for (var i = 0; i < colors.length; i++)
            Expanded(
              child: Semantics(
                button: true,
                selected: i == selected,
                label: '$title: ${labels[i]}',
                excludeSemantics: true,
                child: InkWell(
                  key: Key('avatar-${title.toLowerCase()}-$i'),
                  customBorder: const CircleBorder(),
                  onTap: () => onSelected(i),
                  child: SizedBox(
                    height: 48,
                    child: Center(
                      child: Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: colors[i],
                          shape: BoxShape.circle,
                          border: Border.all(
                            width: i == selected ? 3 : 1,
                            color: i == selected
                                ? scheme.primary
                                : scheme.outlineVariant,
                          ),
                        ),
                        child: i == selected
                            ? Icon(
                                Icons.check,
                                size: 16,
                                color: colors[i].computeLuminance() > 0.3
                                    ? AppPalette.ink
                                    : AppPalette.white,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

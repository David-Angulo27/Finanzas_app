import 'package:material_ui/material_ui.dart';

import '../../../app/theme/avatar_palette.dart';
import '../../../domain/profile/avatar_config.dart';
import '../avatar/voxel_avatar.dart';
import '../avatar_catalog.dart';

/// Muestra el avatar del usuario en un círculo. Un avatar voxel se dibuja
/// enfocado en la cara; los avatares emoji de antes se siguen mostrando
/// (D52). Sin avatar: la inicial del nombre o, sin nombre, el avatar voxel
/// por defecto.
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
    final voxel =
        AvatarConfig.tryParse(avatarKey) ??
        (emoji == null && initial == null ? AvatarConfig.defaults : null);

    if (voxel != null) {
      return Semantics(
        label: 'Avatar',
        image: true,
        excludeSemantics: true,
        child: ClipOval(
          child: ColoredBox(
            color: scheme.primaryContainer,
            child: SizedBox.square(
              dimension: radius * 2,
              child: VoxelAvatar(config: voxel, framing: AvatarFraming.face),
            ),
          ),
        ),
      );
    }
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primaryContainer,
      foregroundColor: scheme.onPrimaryContainer,
      child: Text(
        emoji ?? initial!,
        style: TextStyle(fontSize: radius * (emoji != null ? 1.0 : 0.8)),
      ),
    );
  }
}

/// Editor del avatar: vista previa grande (se gira arrastrando), peinado y
/// tres filas de colores. Solo cambia la configuración; el buzo verde de
/// Hoymoni no se elige.
class AvatarEditor extends StatefulWidget {
  const AvatarEditor({
    required this.selected,
    required this.onChanged,
    this.showcase = false,
    super.key,
  });

  /// Clave guardada; si no es un avatar voxel, se parte del de por defecto.
  final String? selected;
  final ValueChanged<String> onChanged;

  /// Presentación del recorrido inicial (D57): la vista previa va en una
  /// tarjeta ancha con flechas para pasar de un peinado a otro. Las opciones
  /// son las mismas.
  final bool showcase;

  /// Calcula en momentos libres las figuras que el editor muestra al abrirse
  /// (la vista previa y los cuatro peinados), para que aparezca sin trabarse.
  static void prewarm(String? selected) {
    final config = AvatarConfig.tryParse(selected) ?? AvatarConfig.defaults;
    VoxelMesh.prewarm([
      for (final style in AvatarStyle.values) config.copyWith(style: style),
    ]);
  }

  @override
  State<AvatarEditor> createState() => _AvatarEditorState();
}

class _AvatarEditorState extends State<AvatarEditor> {
  late AvatarConfig _config =
      AvatarConfig.tryParse(widget.selected) ?? AvatarConfig.defaults;
  double _yaw = VoxelAvatar.defaultYaw;

  void _set(AvatarConfig config) {
    setState(() => _config = config);
    widget.onChanged(config.key);
  }

  /// Peinado anterior o siguiente (con las flechas de la tarjeta).
  void _cycleStyle(int step) {
    const styles = AvatarStyle.values;
    final next = (_config.style.index + step) % styles.length;
    _set(_config.copyWith(style: styles[next]));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final preview = Semantics(
      label: 'Vista previa del avatar. Arrastra para girarlo.',
      image: true,
      excludeSemantics: true,
      child: GestureDetector(
        key: const Key('avatar-preview'),
        onHorizontalDragUpdate: (d) =>
            setState(() => _yaw = (_yaw + d.delta.dx * 0.012).clamp(-1.2, 1.2)),
        onDoubleTap: () => setState(() => _yaw = VoxelAvatar.defaultYaw),
        child: widget.showcase
            ? SizedBox(
                height: 176,
                child: VoxelAvatar(config: _config, yaw: _yaw),
              )
            : DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 168,
                  child: VoxelAvatar(config: _config, yaw: _yaw),
                ),
              ),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.showcase)
          DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: BorderRadius.circular(28),
            ),
            child: Row(
              children: [
                _ArrowButton(
                  key: const Key('avatar-previous'),
                  icon: Icons.chevron_left,
                  tooltip: 'Peinado anterior',
                  onPressed: () => _cycleStyle(-1),
                ),
                Expanded(child: preview),
                _ArrowButton(
                  key: const Key('avatar-next'),
                  icon: Icons.chevron_right,
                  tooltip: 'Peinado siguiente',
                  onPressed: () => _cycleStyle(1),
                ),
              ],
            ),
          )
        else
          Center(child: preview),
        const SizedBox(height: 16),
        Text('Peinado', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        Row(
          children: [
            for (final style in AvatarStyle.values)
              Expanded(
                child: _StyleOption(
                  config: _config.copyWith(style: style),
                  selected: _config.style == style,
                  onTap: () => _set(_config.copyWith(style: style)),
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

/// Flecha redonda blanca sobre la tarjeta del avatar.
class _ArrowButton extends StatelessWidget {
  const _ArrowButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(6),
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: scheme.surfaceContainerLowest,
          foregroundColor: scheme.primary,
        ),
        icon: Icon(icon),
      ),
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
      label: 'Peinado ${config.style.label.toLowerCase()}',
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
                // nombre del peinado.
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: VoxelAvatar(
                    config: config,
                    framing: AvatarFraming.face,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                config.style.label,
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
                                    ? AvatarPalette.lash
                                    : AvatarPalette.cord,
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

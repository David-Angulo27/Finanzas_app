import 'package:material_ui/material_ui.dart';

import '../emojis/hoymoni_emoji.dart';

/// Dibujo de un emoji (D83). Si no está en el paquete de Hoymoni, se muestra
/// el del teléfono. No lo lee el lector de pantalla: siempre va junto a su
/// nombre.
class EmojiIcon extends StatelessWidget {
  EmojiIcon(String emoji, {this.size = 24, this.dark, super.key})
    : drawing = HoymoniEmoji.of(emoji),
      fallback = emoji;

  const EmojiIcon.drawing(
    HoymoniEmoji this.drawing, {
    this.size = 24,
    this.dark,
    super.key,
  }) : fallback = '';

  final HoymoniEmoji? drawing;
  final String fallback;

  /// Lado del dibujo. Crece con la letra del teléfono, como un emoji.
  final double size;

  /// Si el fondo es oscuro. Por defecto, según el tema.
  final bool? dark;

  /// Un emoji de letra 20 ocupa unos 24 puntos.
  static const _perFont = 1.2;

  @override
  Widget build(BuildContext context) {
    final text = ExcludeSemantics(
      child: Text(fallback, style: TextStyle(fontSize: size / _perFont)),
    );
    final drawing = this.drawing;
    if (drawing == null) return text;
    return _DrawingImage(
      drawing: drawing,
      size: MediaQuery.textScalerOf(context).scale(size),
      dark: dark ?? Theme.of(context).brightness == Brightness.dark,
    );
  }
}

class _DrawingImage extends StatelessWidget {
  const _DrawingImage({
    required this.drawing,
    required this.size,
    required this.dark,
  });

  final HoymoniEmoji drawing;
  final double size;
  final bool dark;

  @override
  Widget build(BuildContext context) => Image.asset(
    drawing.asset(dark: dark),
    width: size,
    height: size,
    filterQuality: FilterQuality.medium,
    gaplessPlayback: true,
    excludeFromSemantics: true,
  );
}

/// Círculo con un dibujo, para el comienzo de una fila.
class EmojiAvatar extends StatelessWidget {
  EmojiAvatar(String emoji, {super.key}) : icon = EmojiIcon(emoji, size: 26);

  EmojiAvatar.drawing(HoymoniEmoji drawing, {super.key})
    : icon = EmojiIcon.drawing(drawing, size: 26);

  final EmojiIcon icon;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return CircleAvatar(
      backgroundColor: scheme.secondaryContainer,
      foregroundColor: scheme.onSecondaryContainer,
      child: icon,
    );
  }
}

/// Texto en el que los emojis conocidos se ven con su dibujo. Lo demás queda
/// igual que en un [Text].
class EmojiText extends StatelessWidget {
  const EmojiText(
    this.text, {
    this.style,
    this.maxLines,
    this.overflow,
    this.leading,
    super.key,
  });

  final String text;
  final TextStyle? style;
  final int? maxLines;
  final TextOverflow? overflow;

  /// Un dibujo antes del texto, para los que no tienen emoji del teléfono
  /// (como el de una transferencia).
  final HoymoniEmoji? leading;

  @override
  Widget build(BuildContext context) {
    final parts = [
      if (leading case final drawing?) (text: '', drawing: drawing),
      ...HoymoniEmoji.split(text),
    ];
    if (parts.every((p) => p.drawing == null)) {
      return Text(text, style: style, maxLines: maxLines, overflow: overflow);
    }
    final effective = DefaultTextStyle.of(context).style.merge(style);
    // Letra clara = fondo oscuro. Más fiable que el tema: los avisos de abajo
    // van al revés que el resto de la pantalla.
    final color = effective.color ?? Theme.of(context).colorScheme.onSurface;
    final dark =
        ThemeData.estimateBrightnessForColor(color) == Brightness.light;
    return Text.rich(
      TextSpan(
        children: [
          for (final p in parts)
            if (p.drawing case final drawing?)
              WidgetSpan(
                alignment: PlaceholderAlignment.middle,
                // El texto ya agranda lo que lleva dentro con la letra del
                // teléfono: aquí va el tamaño sin escalar.
                child: Padding(
                  padding: const EdgeInsets.only(right: 3),
                  child: _DrawingImage(
                    drawing: drawing,
                    size: (effective.fontSize ?? 14) * 1.3,
                    dark: dark,
                  ),
                ),
              )
            else
              TextSpan(text: p.text),
        ],
      ),
      style: style,
      maxLines: maxLines,
      overflow: overflow,
      semanticsLabel: parts
          .where((p) => p.drawing == null)
          .map((p) => p.text.trim())
          .where((t) => t.isNotEmpty)
          .join(' '),
    );
  }
}

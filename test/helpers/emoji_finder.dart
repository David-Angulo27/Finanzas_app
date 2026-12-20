import 'package:finanzas_app/shared/widgets/emoji_view.dart';
import 'package:flutter_test/flutter_test.dart';

/// Texto con emojis que se muestran como dibujos (D83): [find.text] no lo
/// encuentra, porque el emoji ya no es una letra.
Finder findEmojiText(String text) => find.byWidgetPredicate(
  (w) => w is EmojiText && w.text == text,
  description: 'EmojiText "$text"',
);

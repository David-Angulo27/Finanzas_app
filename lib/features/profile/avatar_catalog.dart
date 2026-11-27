/// Catálogo de avatares.
///
/// El repositorio es público, así que aquí solo hay avatares libres (emoji)
/// que evocan videojuegos de consola. Las imágenes de personajes con derechos
/// (Mario, Link, Pac-Man…) se podrán agregar localmente en
/// `assets/avatars_local/`, una carpeta excluida de Git, y se registrarán con
/// claves `local:<nombre>` cuando se implemente esa galería.
///
/// Las claves se guardan en la base de datos, por eso tienen prefijo de tipo:
/// cambiar la fuente de un avatar no rompe perfiles existentes.
abstract final class AvatarCatalog {
  static const emojiPrefix = 'emoji:';

  static const builtIn = <String>[
    'emoji:🎮',
    'emoji:🕹️',
    'emoji:👾',
    'emoji:🍄',
    'emoji:⭐',
    'emoji:🗡️',
    'emoji:🛡️',
    'emoji:👑',
    'emoji:🦍',
    'emoji:🐉',
    'emoji:🍒',
    'emoji:👻',
  ];

  static const fallback = 'emoji:🎮';

  /// Texto a mostrar para una clave; `null` si el tipo aún no está soportado.
  static String? emojiFor(String? key) {
    if (key == null || !key.startsWith(emojiPrefix)) return null;
    return key.substring(emojiPrefix.length);
  }
}

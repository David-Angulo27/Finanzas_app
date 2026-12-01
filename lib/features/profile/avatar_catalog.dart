/// Avatares emoji de la primera versión. Desde D52 se eligen avatares voxel
/// (`voxel:…`, ver `AvatarConfig`); estos se conservan solo para mostrar los
/// perfiles que ya tenían uno guardado.
///
/// Las claves se guardan en la base de datos, por eso tienen prefijo de tipo:
/// cambiar la fuente de un avatar no rompe perfiles existentes.
abstract final class AvatarCatalog {
  static const emojiPrefix = 'emoji:';

  /// Texto a mostrar para una clave; `null` si el tipo aún no está soportado.
  static String? emojiFor(String? key) {
    if (key == null || !key.startsWith(emojiPrefix)) return null;
    return key.substring(emojiPrefix.length);
  }
}

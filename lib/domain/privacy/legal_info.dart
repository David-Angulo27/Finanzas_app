/// Datos de quien publica Hoymoni. Los que van entre corchetes son
/// **marcadores**: hay que llenarlos antes de publicar y luego rehacer las
/// páginas con `dart run tool/legal_pages.dart` (ver legal/README.md).
///
/// Serán públicos, en la app, en la web y en este repositorio.
abstract final class LegalInfo {
  static const app = 'Hoymoni';

  static const responsible = '[NOMBRE_RESPONSABLE]';
  static const address = '[DIRECCION]';
  static const city = '[CIUDAD]';
  static const email = '[CORREO_CONTACTO]';
  static const phone = '[TELEFONO_CONTACTO]';

  /// Desde cuándo rige la versión actual de la política.
  static const effectiveDate = '[FECHA_VIGENCIA]';

  /// Lo que falta por llenar en [text].
  static Set<String> pendingIn(String text) => {
    for (final m in RegExp(
      r'\[[A-ZÁÉÍÓÚÑ]+(?:_[A-ZÁÉÍÓÚÑ]+)*\]',
    ).allMatches(text))
      m[0]!,
  };
}

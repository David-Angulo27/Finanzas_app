/// Datos de quien publica Hoymoni. Los que van entre corchetes son
/// **marcadores**: hay que llenarlos antes de publicar y luego rehacer las
/// páginas con `dart run tool/legal_pages.dart` (ver legal/README.md).
///
/// Serán públicos, en la app, en la web y en este repositorio.
abstract final class LegalInfo {
  static const app = 'Hoymoni';

  static const responsible = 'David Alejandro Angulo Sanchez';
  static const address = 'Tv. 34A Bis # 40A Sur - 10';
  static const city = 'Bogotá';
  static const email = 'dangulo973@gmail.com';
  static const phone = '+57 314 339 3862';

  /// Desde cuándo rige la versión actual de la política.
  static const effectiveDate = '11 de diciembre de 2026';

  /// Lo que falta por llenar en [text].
  static Set<String> pendingIn(String text) => {
    for (final m in RegExp(
      r'\[[A-ZÁÉÍÓÚÑ]+(?:_[A-ZÁÉÍÓÚÑ]+)*\]',
    ).allMatches(text))
      m[0]!,
  };
}

import 'package:flutter/services.dart';

import '../../domain/privacy/legal_info.dart';

/// Abre la app de correo y enlaces de Google. Las pruebas lo sustituyen.
abstract interface class ExternalLinks {
  /// Un correo nuevo para [address]. `false` si no hay con qué abrirlo.
  Future<bool> mail(String address, {required String subject});

  /// La hoja de Google Sheets de la app (D87), en la app de Sheets o en el
  /// navegador. `false` si no hay con qué abrirla.
  Future<bool> sheet(Uri url);

  /// El formulario de sugerencias (D92), en el navegador. Sin datos de la
  /// persona en el enlace. `false` si no hay con qué abrirlo.
  Future<bool> suggestions();
}

final class SystemExternalLinks implements ExternalLinks {
  const SystemExternalLinks();

  static const _channel = MethodChannel('finanzas/security');

  @override
  Future<bool> mail(String address, {required String subject}) async {
    try {
      return await _channel.invokeMethod<bool>('openMail', {
            'uri':
                'mailto:${Uri.encodeComponent(address)}'
                '?subject=${Uri.encodeComponent(subject)}',
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> suggestions() => sheet(Uri.parse(LegalInfo.suggestionsForm));

  @override
  Future<bool> sheet(Uri url) async {
    try {
      return await _channel.invokeMethod<bool>('openSheet', {
            'uri': url.toString(),
          }) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }
}

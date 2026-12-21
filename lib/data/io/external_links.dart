import 'package:flutter/services.dart';

/// Abre la app de correo del teléfono. Las pruebas lo sustituyen.
abstract interface class ExternalLinks {
  /// Un correo nuevo para [address]. `false` si no hay con qué abrirlo.
  Future<bool> mail(String address, {required String subject});

  /// La hoja de Google Sheets de la app (D87), en la app de Sheets o en el
  /// navegador. `false` si no hay con qué abrirla.
  Future<bool> sheet(Uri url);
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

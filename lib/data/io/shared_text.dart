import 'package:flutter/services.dart';

/// Texto que llegó con "Compartir" desde otra app (D66).
abstract interface class SharedTextInbox {
  /// El texto pendiente, una sola vez; `null` si no hay.
  Future<String?> take();
}

final class SystemSharedTextInbox implements SharedTextInbox {
  const SystemSharedTextInbox();

  static const _channel = MethodChannel('finanzas/capture');

  @override
  Future<String?> take() async {
    try {
      final text = await _channel.invokeMethod<String>('takeSharedText');
      return text == null || text.trim().isEmpty ? null : text;
    } on MissingPluginException {
      // iOS, y las pruebas.
      return null;
    }
  }
}

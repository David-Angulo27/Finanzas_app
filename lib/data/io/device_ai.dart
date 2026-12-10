import 'package:flutter/services.dart';

import '../../domain/capture/device_ai.dart';

/// Gemini Nano, el modelo que algunos teléfonos Android traen por dentro
/// (D66, capa 3). Solo con la app a la vista: Android no lo permite en
/// segundo plano.
final class SystemDeviceAi implements DeviceAi {
  const SystemDeviceAi();

  static const _channel = MethodChannel('finanzas/ai');

  @override
  Future<DeviceAiStatus> status() async =>
      DeviceAiStatus.values.asNameMap()[await _call('status')] ??
      DeviceAiStatus.unavailable;

  @override
  Future<void> download() => _call('download');

  @override
  Future<String?> ask(String prompt) => _call('ask', prompt);

  Future<String?> _call(String method, [String? argument]) async {
    try {
      return await _channel.invokeMethod<String>(method, argument);
    } on MissingPluginException {
      // iOS, con la app cerrada, y las pruebas.
      return null;
    } on PlatformException {
      // Ocupado, sin cupo o en segundo plano: se sigue sin él.
      return null;
    }
  }
}

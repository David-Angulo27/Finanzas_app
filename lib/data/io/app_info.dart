import 'package:flutter/services.dart';

/// Datos de la app instalada. Las pruebas lo sustituyen.
abstract interface class AppInfo {
  /// La versión que ve la persona (por ejemplo "1.0.0"), la misma de la
  /// tienda. `null` si el teléfono no la da.
  Future<String?> version();
}

/// Lee la versión del propio paquete instalado: sale de `version:` en
/// pubspec.yaml al compilar, así que nunca se escribe a mano.
final class SystemAppInfo implements AppInfo {
  const SystemAppInfo();

  static const _channel = MethodChannel('finanzas/security');

  @override
  Future<String?> version() async {
    try {
      final v = await _channel.invokeMethod<String>('appVersion');
      return (v == null || v.trim().isEmpty) ? null : v.trim();
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}

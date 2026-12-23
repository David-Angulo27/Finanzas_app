import 'package:flutter/services.dart';

import 'capture_bridge.dart';

/// Si el teléfono todavía deja preguntar por las notificaciones.
enum NotificationPrompt {
  /// No hay pregunta (antes de Android 13): solo se cambia en los ajustes.
  none,

  /// Ya dijo que no una vez, y Android deja preguntar otra.
  again,

  /// Nunca se ha preguntado, o Android ya no deja: no hay cómo distinguirlo.
  unknown,
}

/// Los ajustes del teléfono para esta app (D72). Las pruebas lo sustituyen.
abstract interface class PhonePermissions {
  Future<NotificationPrompt> notificationPrompt();

  /// Abre los ajustes de la app y espera a que el usuario vuelva.
  Future<void> openAppSettings();

  /// Si la app tiene el permiso de cámara (D102).
  Future<bool> cameraGranted();

  /// Lo pregunta el teléfono. Si ya estaba concedido, no pregunta.
  Future<PhoneAnswer> askCamera();
}

final class SystemPhonePermissions implements PhonePermissions {
  const SystemPhonePermissions();

  static const _channel = MethodChannel('finanzas/security');

  @override
  Future<NotificationPrompt> notificationPrompt() async {
    try {
      final name = await _channel.invokeMethod<String>('notificationPrompt');
      return NotificationPrompt.values.asNameMap()[name] ??
          NotificationPrompt.unknown;
    } on MissingPluginException {
      return NotificationPrompt.unknown;
    }
  }

  @override
  Future<void> openAppSettings() =>
      _channel.invokeMethod<void>('openAppSettings');

  @override
  Future<bool> cameraGranted() async {
    try {
      return await _channel.invokeMethod<bool>('cameraGranted') ?? false;
    } on MissingPluginException {
      // Sin el lado nativo (pruebas, escritorio) no hay permisos que pedir.
      return true;
    }
  }

  @override
  Future<PhoneAnswer> askCamera() async {
    try {
      final name = await _channel.invokeMethod<String>('askCamera');
      return PhoneAnswer.values.asNameMap()[name] ?? PhoneAnswer.denied;
    } on MissingPluginException {
      return PhoneAnswer.granted;
    }
  }

  /// Abre los ajustes de notificaciones y espera a que el usuario vuelva.
  Future<void> openNotificationSettings() =>
      _channel.invokeMethod<void>('openNotificationSettings');
}

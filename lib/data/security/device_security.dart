import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';

/// Huella o rostro del teléfono. Las pruebas lo sustituyen.
abstract interface class BiometricAuth {
  /// El teléfono tiene huella o rostro configurados.
  Future<bool> isAvailable();

  /// `true` si la persona se identificó.
  Future<bool> authenticate(String reason);
}

final class LocalBiometricAuth implements BiometricAuth {
  LocalBiometricAuth();

  final _auth = LocalAuthentication();

  @override
  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported() &&
          (await _auth.getAvailableBiometrics()).isNotEmpty;
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(
        localizedReason: reason,
        // Solo huella o rostro: la alternativa es el PIN de la app, no el
        // bloqueo del teléfono.
        biometricOnly: true,
        persistAcrossBackgrounding: true,
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Desbloquear Finanzas',
            signInHint: 'Usa tu huella o tu rostro',
            cancelButton: 'Usar PIN',
          ),
        ],
      );
    } on Object {
      return false;
    }
  }
}

/// Oculta la app en "recientes" y bloquea capturas (FLAG_SECURE de Android).
/// Las pruebas lo sustituyen.
abstract interface class WindowPrivacy {
  Future<void> setHidden({required bool hidden});
}

final class SystemWindowPrivacy implements WindowPrivacy {
  const SystemWindowPrivacy();

  static const _channel = MethodChannel('finanzas/security');

  @override
  Future<void> setHidden({required bool hidden}) async {
    try {
      await _channel.invokeMethod<void>('setSecure', {'enabled': hidden});
    } on MissingPluginException {
      // Plataforma sin soporte: no hay nada que ocultar.
    }
  }
}

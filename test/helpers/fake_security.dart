import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/security/device_security.dart';
import 'package:finanzas_app/data/security/pin_hasher.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

/// Huella simulada: responde lo que diga [result].
final class FakeBiometricAuth implements BiometricAuth {
  FakeBiometricAuth({this.available = false, this.result = true});

  bool available;
  bool result;
  int prompts = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate(String reason) async {
    prompts++;
    return result;
  }
}

final class FakeWindowPrivacy implements WindowPrivacy {
  bool hidden = false;

  @override
  Future<void> setHidden({required bool hidden}) async => this.hidden = hidden;
}

/// Pocas iteraciones: en las pruebas importa la lógica, no la lentitud.
const testPinHasher = PinHasher(iterations: 1000);

/// Seguridad en memoria para las pruebas de pantallas (sin PIN si no se
/// indica otro almacén).
List<Override> securityOverrides({
  MemorySecureStore? store,
  BiometricAuth? biometrics,
  WindowPrivacy? privacy,
}) {
  final secure = store ?? MemorySecureStore();
  return [
    secureStoreProvider.overrideWithValue(secure),
    securityRepositoryProvider.overrideWithValue(
      SecurityRepository(secure, testPinHasher),
    ),
    biometricAuthProvider.overrideWithValue(biometrics ?? FakeBiometricAuth()),
    windowPrivacyProvider.overrideWithValue(privacy ?? FakeWindowPrivacy()),
  ];
}

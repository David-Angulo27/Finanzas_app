import 'package:finanzas_app/app/account.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/account/auth_service.dart';
import 'package:finanzas_app/data/io/phone_permissions.dart';
import 'package:finanzas_app/data/security/device_security.dart';
import 'package:finanzas_app/data/security/pin_hasher.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/features/onboarding/presentation/onboarding_hero.dart';
import 'package:flutter_riverpod/misc.dart' show Override;

import 'fake_auth.dart';
import 'fake_permissions.dart';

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

/// Seguridad en memoria (y el avatar del recorrido, quieto) para las pruebas de pantallas (sin PIN si no se
/// indica otro almacén). Por defecto ya se eligió entrar "sin cuenta" (D56),
/// para ir directo a la configuración o al inicio; con `accountMode: null`
/// se ve la bienvenida.
List<Override> securityOverrides({
  MemorySecureStore? store,
  BiometricAuth? biometrics,
  WindowPrivacy? privacy,
  PhonePermissions? phone,
  AccountMode? accountMode = AccountMode.local,
  AuthService? auth,
}) {
  final secure = store ?? MemorySecureStore();
  if (accountMode != null) {
    secure.values.putIfAbsent(AccountRepository.key, () => accountMode.name);
  }
  return [
    authServiceProvider.overrideWithValue(auth ?? FakeAuthService()),
    secureStoreProvider.overrideWithValue(secure),
    securityRepositoryProvider.overrideWithValue(
      SecurityRepository(secure, testPinHasher),
    ),
    biometricAuthProvider.overrideWithValue(biometrics ?? FakeBiometricAuth()),
    windowPrivacyProvider.overrideWithValue(privacy ?? FakeWindowPrivacy()),
    phonePermissionsProvider.overrideWithValue(phone ?? FakePhonePermissions()),
    idleMotionProvider.overrideWithValue(false),
  ];
}

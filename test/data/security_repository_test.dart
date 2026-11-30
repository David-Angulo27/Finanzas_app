import 'package:finanzas_app/data/security/pin_hasher.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/security/security.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const hasher = PinHasher(iterations: 1000);

  test('el PIN se guarda como huella con sal, nunca en claro', () async {
    final a = await hasher.hash('2580');
    final b = await hasher.hash('2580');
    expect(a, startsWith(r'pbkdf2-sha256$1000$'));
    expect(a, isNot(contains('2580')));
    expect(a, isNot(b), reason: 'cada huella lleva su propia sal');
    expect(await hasher.verify('2580', a), isTrue);
    expect(await hasher.verify('2581', a), isFalse);
    expect(await hasher.verify('2580', 'basura'), isFalse);
    expect(await hasher.verify('2580', r'pbkdf2-sha256$0$AA==$AA=='), isFalse);
  });

  test('una huella con otras iteraciones se sigue verificando', () async {
    final old = await const PinHasher(iterations: 500).hash('2580');
    expect(await hasher.verify('2580', old), isTrue);
  });

  test('ajustes: crear, verificar, cambiar y quitar el PIN', () async {
    final store = MemorySecureStore();
    final repo = SecurityRepository(store, hasher);

    var settings = await repo.load();
    expect(settings.pinEnabled, isFalse);
    expect(settings.autoLock, AutoLock.immediately);

    await expectLater(repo.setPin('1234'), throwsA(isA<DomainException>()));
    await repo.setPin('19732');
    settings = await repo.load();
    expect(settings.pinLength, 5);
    expect(await repo.verifyPin('19732'), isTrue);
    expect(await repo.verifyPin('19733'), isFalse);
    expect(store.values.values.any((v) => v.contains('19732')), isFalse);

    await repo.setBiometrics(enabled: true);
    await repo.setAutoLock(AutoLock.oneMinute);
    await repo.setHideContent(enabled: true);
    settings = await repo.load();
    expect(settings.biometricsEnabled, isTrue);
    expect(settings.autoLock, AutoLock.oneMinute);
    expect(settings.hideContent, isTrue);

    await repo.removePin();
    settings = await repo.load();
    expect(settings.pinEnabled, isFalse);
    expect(
      settings.biometricsEnabled,
      isFalse,
      reason: 'sin PIN no hay huella',
    );
    expect(await repo.verifyPin('19732'), isFalse);
  });

  test('los intentos fallidos sobreviven a cerrar la app', () async {
    final store = MemorySecureStore();
    final until = DateTime.utc(2026, 11, 30, 10, 0, 30);
    await SecurityRepository(
      store,
      hasher,
    ).saveLockout(LockoutState(failures: 5, lockedUntil: until));
    final loaded = await SecurityRepository(store, hasher).loadLockout();
    expect(loaded.failures, 5);
    expect(loaded.lockedUntil, until);

    // Cambiar el PIN reinicia los intentos.
    await SecurityRepository(store, hasher).setPin('2580');
    expect((await SecurityRepository(store, hasher).loadLockout()).failures, 0);
  });
}

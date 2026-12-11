import '../../domain/errors.dart';
import '../../domain/security/security.dart';
import 'pin_hasher.dart';
import 'secure_store.dart';

/// Ajustes de seguridad y estado del bloqueo, en el almacenamiento seguro del
/// teléfono (no en la base de datos: no viajan en las copias de seguridad).
final class SecurityRepository {
  SecurityRepository(this._store, [this._hasher = const PinHasher()]);

  final SecureStore _store;
  final PinHasher _hasher;

  static const _pinHash = 'pin_hash';
  static const _pinLength = 'pin_length';
  static const _biometrics = 'biometrics';
  static const _autoLock = 'auto_lock';
  static const _hideContent = 'hide_content';
  static const _failures = 'lock_failures';
  static const _lockedUntil = 'locked_until';
  static const _lastBackup = 'last_backup_at';
  static const _backupReminderSnooze = 'backup_reminder_snoozed_until';
  static const _hideAmounts = 'hide_amounts';
  static const _notificationsOffered = 'notifications_offered';
  static const _notificationsRefused = 'notifications_refused';

  Future<SecuritySettings> load() async {
    final hash = await _store.read(_pinHash);
    final length = int.tryParse(await _store.read(_pinLength) ?? '');
    final hasPin = hash != null && length != null;
    return SecuritySettings(
      pinLength: hasPin ? length : null,
      biometricsEnabled: hasPin && await _store.read(_biometrics) == 'true',
      autoLock: AutoLock.byName(await _store.read(_autoLock)),
      hideContent: await _store.read(_hideContent) == 'true',
    );
  }

  /// Crea o cambia el PIN y reinicia los intentos fallidos.
  Future<void> setPin(String pin) async {
    final error = PinRules.validate(pin);
    if (error != null) throw DomainException(error);
    await _store.write(_pinHash, await _hasher.hash(pin));
    await _store.write(_pinLength, '${pin.length}');
    await saveLockout(LockoutState.none);
  }

  Future<bool> verifyPin(String pin) async {
    final hash = await _store.read(_pinHash);
    if (hash == null) return false;
    return _hasher.verify(pin, hash);
  }

  /// Quita el bloqueo (y con él la huella).
  Future<void> removePin() async {
    await _store.delete(_pinHash);
    await _store.delete(_pinLength);
    await _store.delete(_biometrics);
    await saveLockout(LockoutState.none);
  }

  Future<void> setBiometrics({required bool enabled}) =>
      _store.write(_biometrics, '$enabled');

  Future<void> setAutoLock(AutoLock value) =>
      _store.write(_autoLock, value.name);

  Future<void> setHideContent({required bool enabled}) =>
      _store.write(_hideContent, '$enabled');

  Future<LockoutState> loadLockout() async {
    final failures = int.tryParse(await _store.read(_failures) ?? '') ?? 0;
    final until = DateTime.tryParse(await _store.read(_lockedUntil) ?? '');
    return LockoutState(failures: failures, lockedUntil: until);
  }

  Future<void> saveLockout(LockoutState state) async {
    await _store.write(_failures, '${state.failures}');
    final until = state.lockedUntil;
    if (until == null) {
      await _store.delete(_lockedUntil);
    } else {
      await _store.write(_lockedUntil, until.toUtc().toIso8601String());
    }
  }

  Future<DateTime?> lastBackupAt() async =>
      DateTime.tryParse(await _store.read(_lastBackup) ?? '')?.toLocal();

  Future<void> setLastBackupAt(DateTime value) =>
      _store.write(_lastBackup, value.toUtc().toIso8601String());

  /// Hasta cuándo el usuario pospuso el recordatorio de copia ("Más tarde").
  Future<DateTime?> backupReminderSnoozedUntil() async =>
      DateTime.tryParse(await _store.read(_backupReminderSnooze) ?? '')
          ?.toLocal();

  Future<void> snoozeBackupReminderUntil(DateTime value) =>
      _store.write(_backupReminderSnooze, value.toUtc().toIso8601String());

  /// Si el usuario ocultó las cifras con el ojo del inicio. Se recuerda hasta
  /// que lo vuelva a tocar, también al cerrar y abrir la app.
  Future<bool> hideAmounts() async => await _store.read(_hideAmounts) == 'true';

  Future<void> setHideAmounts({required bool hidden}) =>
      _store.write(_hideAmounts, '$hidden');

  /// Si ya se explicó para qué son las notificaciones (D72): solo se ofrecen
  /// una vez sin que el usuario las pida.
  Future<bool> notificationsOffered() async =>
      await _store.read(_notificationsOffered) == 'true';

  Future<void> setNotificationsOffered() =>
      _store.write(_notificationsOffered, 'true');

  /// Si el teléfono preguntó por las notificaciones y el usuario no las
  /// permitió.
  Future<bool> notificationsRefused() async =>
      await _store.read(_notificationsRefused) == 'true';

  Future<void> setNotificationsRefused({required bool refused}) =>
      _store.write(_notificationsRefused, '$refused');
}

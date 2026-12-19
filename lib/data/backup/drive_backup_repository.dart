import 'dart:convert';

import '../../domain/backup/drive_backup.dart';
import '../security/secure_store.dart';
import 'backup_cipher.dart';

/// Ajustes de las copias en Drive y la clave que las cifra, en el almacén
/// seguro del teléfono (Android Keystore). La clave nunca va en la base de
/// datos, en SharedPreferences ni en un archivo sin cifrar (D77).
final class DriveBackupRepository {
  const DriveBackupRepository(this._store);

  final SecureStore _store;

  static const _state = 'drive_backup';
  static const _key = 'drive_backup_key';

  Future<DriveBackupState> load() async {
    final text = await _store.read(_state);
    if (text == null) return const DriveBackupState();
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return DriveBackupState(
        isEnabled: json['enabled'] == true,
        frequency:
            DriveFrequency.values.asNameMap()[json['frequency']] ??
            DriveFrequency.weekly,
        wifiOnly: json['wifiOnly'] != false,
        email: json['email'] as String?,
        lastSuccessAt: DateTime.tryParse(json['lastSuccess'] as String? ?? '')
            ?.toLocal(),
        failures: json['failures'] as int? ?? 0,
        lastProblem: DriveProblem.byName(json['problem'] as String?),
      );
    } on Object {
      return const DriveBackupState();
    }
  }

  Future<void> save(DriveBackupState state) => _store.write(
    _state,
    jsonEncode({
      'enabled': state.isEnabled,
      'frequency': state.frequency.name,
      'wifiOnly': state.wifiOnly,
      'email': state.email,
      'lastSuccess': state.lastSuccessAt?.toUtc().toIso8601String(),
      'failures': state.failures,
      'problem': state.lastProblem?.name,
    }),
  );

  Future<BackupKey?> loadKey() async {
    final text = await _store.read(_key);
    if (text == null) return null;
    try {
      final [rounds, salt, bytes] = text.split(r'$');
      return BackupKey(
        iterations: int.parse(rounds),
        salt: base64Decode(salt),
        bytes: base64Decode(bytes),
      );
    } on Object {
      return null;
    }
  }

  Future<void> saveKey(BackupKey key) => _store.write(
    _key,
    [
      '${key.iterations}',
      base64Encode(key.salt),
      base64Encode(key.bytes),
    ].join(r'$'),
  );

  /// Olvida los ajustes y la clave.
  Future<void> clear() async {
    await _store.delete(_state);
    await _store.delete(_key);
  }
}

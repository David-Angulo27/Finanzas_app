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
  static const _restoreKey = 'drive_restore_key';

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
        includeAttachments: json['attachments'] != false,
        usedBytes: json['used'] as int?,
        pendingAttachments: json['pending'] as int? ?? 0,
        attachmentsProblem: DriveProblem.byName(
          json['attachmentsProblem'] as String?,
        ),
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
      'attachments': state.includeAttachments,
      'used': state.usedBytes,
      'pending': state.pendingAttachments,
      'attachmentsProblem': state.attachmentsProblem?.name,
    }),
  );

  Future<BackupKey?> loadKey() => _readKey(_key);

  Future<void> saveKey(BackupKey key) => _writeKey(_key, key);

  /// La clave para bajar los comprobantes de una copia restaurada, mientras
  /// falten (D84).
  Future<BackupKey?> loadRestoreKey() => _readKey(_restoreKey);

  Future<void> saveRestoreKey(BackupKey? key) =>
      key == null ? _store.delete(_restoreKey) : _writeKey(_restoreKey, key);

  Future<BackupKey?> _readKey(String name) async {
    final text = await _store.read(name);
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

  Future<void> _writeKey(String name, BackupKey key) => _store.write(
    name,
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

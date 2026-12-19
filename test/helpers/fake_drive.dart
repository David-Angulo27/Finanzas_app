import 'dart:io';
import 'dart:typed_data';

import 'package:finanzas_app/data/backup/drive_client.dart';
import 'package:finanzas_app/data/io/backup_schedule.dart';
import 'package:finanzas_app/domain/backup/drive_backup.dart';

const driveEmail = 'persona@example.com';

/// El permiso de Google Drive, simulado.
final class FakeDriveAccess implements DriveAccess {
  FakeDriveAccess({this.isSupported = true});

  @override
  final bool isSupported;

  /// Qué contesta la persona en la ventana de Google.
  bool grants = true;
  bool allowed = false;
  int asked = 0;
  int tokens = 0;
  final forgotten = <String>[];
  final revoked = <String>[];

  @override
  Future<String?> token({String? email, bool ask = false}) async {
    if (!allowed && ask) {
      asked++;
      allowed = grants;
    }
    return allowed ? 'permiso-${++tokens}' : null;
  }

  @override
  Future<void> forget(String token) async => forgotten.add(token);

  @override
  Future<void> revoke(String email) async {
    revoked.add(email);
    allowed = false;
  }
}

/// La carpeta oculta de Drive, en memoria.
final class FakeDriveFiles implements DriveFiles {
  final files = <DriveCopy, Uint8List>{};
  DriveProblem? problem;
  DateTime time = DateTime(2026, 12);
  int _next = 0;

  void _check() {
    if (problem case final p?) throw DriveException(p);
  }

  @override
  Future<String> accountEmail(String? email) async {
    _check();
    return email ?? driveEmail;
  }

  @override
  Future<List<DriveCopy>> list(String? email) async {
    _check();
    return files.keys.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<void> upload(String? email, File file, String name) async {
    _check();
    final bytes = file.readAsBytesSync();
    time = time.add(const Duration(days: 1));
    files[DriveCopy(
          id: 'copia-${_next++}',
          name: name,
          size: bytes.length,
          createdAt: time,
        )] =
        bytes;
  }

  @override
  Future<void> download(String? email, DriveCopy copy, File target) async {
    _check();
    target
      ..createSync(recursive: true)
      ..writeAsBytesSync(files[copy]!);
  }

  @override
  Future<void> delete(String? email, Iterable<DriveCopy> copies) async {
    _check();
    [...copies].forEach(files.remove);
  }
}

final class FakeBackupSchedule implements BackupSchedule {
  /// Lo programado: cada cuánto y si es solo con Wi-Fi.
  (DriveFrequency, bool)? current;
  int replaced = 0;
  int catchUps = 0;

  @override
  Future<void> schedule(
    DriveFrequency frequency, {
    required bool wifiOnly,
    bool replace = false,
  }) async {
    if (replace) replaced++;
    if (replace || current == null) current = (frequency, wifiOnly);
  }

  @override
  Future<void> catchUp({required bool wifiOnly}) async => catchUps++;

  @override
  Future<void> cancel() async => current = null;

  @override
  Future<void> finished({required bool retry}) async {}
}

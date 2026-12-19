import 'dart:io';

import 'package:path/path.dart' as p;

import '../../core/clock.dart';
import '../../domain/backup/backup.dart';
import '../../domain/backup/drive_backup.dart';
import 'app_paths.dart';
import 'backup_service.dart';
import 'drive_backup_repository.dart';
import 'drive_client.dart';

/// Copias automáticas en el Drive de la persona (D77): crea la copia, la
/// cifra en el teléfono, la sube y borra las que sobran. Al Drive solo llega
/// el archivo ya cifrado.
final class DriveBackupService {
  const DriveBackupService(
    this._backups,
    this._repo,
    this._access,
    this._drive,
    this._paths,
    this._clock,
  );

  final BackupService _backups;
  final DriveBackupRepository _repo;
  final DriveAccess _access;
  final DriveFiles _drive;
  final AppPaths _paths;
  final Clock _clock;

  /// Pide el permiso de Drive (puede abrir la ventana de Google) y devuelve
  /// la cuenta. Antes hay que explicarlo (`showDisclosure`).
  Future<String> authorize({String? email}) async {
    if (await _access.token(email: email, ask: true) == null) {
      throw DriveException(DriveProblem.cancelled);
    }
    return _drive.accountEmail(email);
  }

  /// Enciende las copias. [password] solo se usa para derivar la clave: no se
  /// guarda.
  Future<DriveBackupState> activate({
    required String email,
    required String password,
    required DriveFrequency frequency,
    required bool wifiOnly,
  }) async {
    await _repo.saveKey(await _backups.cipher.deriveKey(password));
    final state = DriveBackupState(
      isEnabled: true,
      frequency: frequency,
      wifiOnly: wifiOnly,
      email: email,
    );
    await _repo.save(state);
    return state;
  }

  /// Hace una copia ahora y anota cómo le fue. Con [inBackground], usa su
  /// propia carpeta para no estorbar a la app. Devuelve el problema, o `null`
  /// si quedó guardada.
  Future<DriveProblem?> run({bool inBackground = false}) async {
    final before = await _repo.load();
    if (!before.isEnabled) return null;
    DriveProblem? problem;
    try {
      await _upload(before.email, inBackground ? 'drive-cerrada' : 'drive');
    } on DriveException catch (e) {
      problem = e.problem;
    } on Object {
      problem = DriveProblem.failed;
    }
    // Los ajustes pudieron cambiar mientras subía; si se apagó, así se queda.
    final now = await _repo.load();
    if (!now.isEnabled) return problem;
    // Una app vacía no es un fallo.
    if (problem == DriveProblem.nothingToSave) return problem;
    await _repo.save(
      DriveBackupState(
        isEnabled: true,
        frequency: now.frequency,
        wifiOnly: now.wifiOnly,
        email: now.email,
        lastSuccessAt: problem == null ? _clock.now() : now.lastSuccessAt,
        failures: problem == null ? 0 : now.failures + 1,
        lastProblem: problem,
      ),
    );
    return problem;
  }

  Future<void> _upload(String? email, String folder) async {
    final key = await _repo.loadKey();
    if (key == null) throw DriveException(DriveProblem.noKey);
    // Una app recién instalada no debe ir reemplazando las copias buenas.
    final counts = await _backups.currentCounts();
    if ((counts[BackupCounts.transactions] ?? 0) == 0) {
      throw DriveException(DriveProblem.nothingToSave);
    }
    final dir = Directory(
      p.join((await _paths.workDirectory()).path, '$folder-lista'),
    );
    try {
      final (:file, missingAttachments: _) = await _backups.createBackup(
        dir,
        key: key,
        workName: folder,
      );
      await _drive.upload(email, file, p.basename(file.path));
    } finally {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
    // Si esto falla, la copia ya quedó: la próxima vez se borran las viejas.
    try {
      await _drive.delete(
        email,
        DriveBackupRules.toDelete(await _drive.list(email)),
      );
    } on DriveException {
      return;
    }
  }

  Future<List<DriveCopy>> copies(String? email) => _drive.list(email);

  Future<void> deleteCopies(String? email, Iterable<DriveCopy> copies) =>
      _drive.delete(email, copies);

  /// Descarga [copy], todavía cifrada, para revisarla y restaurarla.
  Future<File> download(String? email, DriveCopy copy) async {
    final dir = Directory(
      p.join((await _paths.workDirectory()).path, 'drive-descargada'),
    );
    if (dir.existsSync()) await dir.delete(recursive: true);
    final file = File(p.join(dir.path, 'copia.cifrado'));
    await _drive.download(email, copy, file);
    return file;
  }

  /// Apaga las copias y olvida la clave. Con [deleteCopies], primero borra
  /// las de Drive: si eso falla, no cambia nada. Devuelve si además se pudo
  /// quitar el acceso de Hoymoni en la cuenta de Google.
  Future<bool> deactivate({required bool deleteCopies}) async {
    final email = (await _repo.load()).email;
    if (deleteCopies) {
      await _drive.delete(email, await _drive.list(email));
    }
    await _repo.clear();
    if (email == null) return true;
    try {
      await _access.revoke(email).timeout(const Duration(seconds: 20));
      return true;
    } on Object {
      return false;
    }
  }
}

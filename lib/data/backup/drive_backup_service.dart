import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../core/clock.dart';
import '../../domain/backup/backup.dart';
import '../../domain/backup/drive_backup.dart';
import '../../domain/errors.dart';
import 'app_paths.dart';
import 'backup_cipher.dart';
import 'backup_service.dart';
import 'drive_backup_repository.dart';
import 'drive_client.dart';

/// [copied]: se subió una copia de los datos. [pending]: comprobantes que
/// faltaron. [used]: lo que ocupa todo en Drive.
typedef _Uploaded = ({
  bool copied,
  int pending,
  DriveProblem? problem,
  int? used,
});

/// Cuántos comprobantes van, de cuántos.
typedef AttachmentProgress = void Function(int done, int total);

/// Copias automáticas en el Drive de la persona (D77): crea la copia, la
/// cifra en el teléfono, la sube y borra las que sobran. Al Drive solo llega
/// lo ya cifrado.
///
/// Va en dos partes (D84): cada comprobante se sube cifrado aparte, una sola
/// vez, y la copia de los datos dice cuáles usa. Así una foto no se vuelve a
/// subir con cada copia.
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
    bool includeAttachments = true,
  }) async {
    await _repo.saveKey(await _backups.cipher.deriveKey(password));
    final state = DriveBackupState(
      isEnabled: true,
      frequency: frequency,
      wifiOnly: wifiOnly,
      email: email,
      includeAttachments: includeAttachments,
    );
    await _repo.save(state);
    return state;
  }

  /// Hace una copia ahora y anota cómo le fue. Con [inBackground], usa su
  /// propia carpeta para no estorbar a la app. Devuelve el problema, o `null`
  /// si quedó guardada.
  Future<DriveProblem?> run({
    bool inBackground = false,
    AttachmentProgress? onProgress,
  }) async {
    final before = await _repo.load();
    if (!before.isEnabled) return null;
    DriveProblem? problem;
    var result = _nothingUploaded;
    try {
      result = await _upload(before, inBackground, onProgress);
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
      problem == null
          ? now.copyWith(
              lastSuccessAt: result.copied ? _clock.now() : null,
              failures: 0,
              lastProblem: () => null,
              usedBytes: result.used,
              pendingAttachments: result.pending,
              attachmentsProblem: () => result.problem,
            )
          : now.copyWith(
              failures: now.failures + 1,
              lastProblem: () => problem,
            ),
    );
    return problem;
  }

  static const _Uploaded _nothingUploaded = (
    copied: false,
    pending: 0,
    problem: null,
    used: null,
  );

  Future<_Uploaded> _upload(
    DriveBackupState state,
    bool inBackground,
    AttachmentProgress? onProgress,
  ) async {
    final email = state.email;
    final folder = inBackground ? 'drive-cerrada' : 'drive';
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
    final names = state.includeAttachments
        ? {
            for (final f in await _backups.attachmentFiles())
              f: DriveBackupRules.attachmentName(
                p.basename(f.path),
                _tagOf(key),
              ),
          }
        : const <File, String>{};
    final last = state.lastSuccessAt;
    final isRetry =
        inBackground &&
        state.failures == 0 &&
        state.pendingAttachments > 0 &&
        last != null &&
        _clock.now().difference(last) < DriveBackupRules.recentCopy;
    final ({int count, DriveProblem? problem}) missing;
    try {
      // Primero los datos: si no cabe todo, o se acaba el tiempo, lo que falta
      // son comprobantes.
      if (!isRetry) {
        final (:file, missingAttachments: _) = await _backups.createBackup(
          dir,
          key: key,
          place: state.includeAttachments
              ? AttachmentsPlace.drive
              : AttachmentsPlace.nowhere,
          workName: folder,
        );
        final name = p.basename(file.path);
        // Antes de subirla: si se corta justo después, ya se sabe qué usa.
        await _writeUses({...await _readUses(), name: names.values.toSet()});
        await _drive.upload(email, file, name);
        await _note(copied: true, pending: names.length);
      }
      missing = await _uploadAttachments(
        email,
        key,
        names,
        dir,
        until: inBackground
            ? DateTime.now().add(DriveBackupRules.backgroundTime)
            : null,
        onProgress: onProgress,
      );
    } finally {
      if (dir.existsSync()) await dir.delete(recursive: true);
    }
    return (
      copied: !isRetry,
      pending: missing.count,
      problem: missing.problem,
      used: await _tidy(email),
    );
  }

  /// Sube cifrados los que no estén. Devuelve cuántos faltaron.
  Future<({int count, DriveProblem? problem})> _uploadAttachments(
    String? email,
    BackupKey key,
    Map<File, String> names,
    Directory work, {
    DateTime? until,
    AttachmentProgress? onProgress,
  }) async {
    if (names.isEmpty) return (count: 0, problem: null);
    final Set<String> there;
    try {
      there = {for (final c in await _drive.list(email)) c.name};
    } on DriveException catch (e) {
      return (count: names.length, problem: e.problem);
    }
    final todo = [
      for (final MapEntry(:key, :value) in names.entries)
        if (!there.contains(value)) (key, value),
    ];
    await _note(pending: todo.length);
    await work.create(recursive: true);
    final encrypted = File(p.join(work.path, 'comprobante.cifrado'));
    for (final (i, (file, name)) in todo.indexed) {
      if (until != null && DateTime.now().isAfter(until)) {
        return (count: todo.length - i, problem: null);
      }
      onProgress?.call(i + 1, todo.length);
      // Lo pudo borrar la persona mientras tanto.
      if (!file.existsSync()) continue;
      try {
        await _backups.cipher.encryptFileWithKey(file, encrypted, key);
        await _drive.upload(email, encrypted, name);
      } on DriveException catch (e) {
        return (count: todo.length - i, problem: e.problem);
      } on FileSystemException {
        // Lo acaba de eliminar la persona: ya no hace falta.
        if (!file.existsSync()) continue;
        return (count: todo.length - i, problem: DriveProblem.failed);
      }
    }
    return (count: 0, problem: null);
  }

  /// Anota la copia apenas suben los datos, y lo que falta: si Android cierra
  /// la app mientras suben los comprobantes, la copia ya cuenta y el
  /// reintento sabe que faltan.
  Future<void> _note({bool copied = false, required int pending}) async {
    final state = await _repo.load();
    if (!state.isEnabled) return;
    await _repo.save(
      state.copyWith(
        lastSuccessAt: copied ? _clock.now() : null,
        failures: copied ? 0 : null,
        lastProblem: copied ? () => null : null,
        pendingAttachments: pending,
      ),
    );
  }

  /// Borra las copias que sobran y los comprobantes que ya no usa ninguna.
  /// Devuelve lo que ocupa lo que queda, o `null` si no se pudo: la copia ya
  /// está hecha, y la próxima vez se vuelve a intentar.
  Future<int?> _tidy(String? email) async {
    try {
      final all = await _drive.list(email);
      final copies = all
          .where((c) => !DriveBackupRules.isAttachment(c))
          .toList();
      final extra = DriveBackupRules.toDelete(copies).toSet();
      final kept = copies.where((c) => !extra.contains(c)).toList();
      final uses = await _readUses();
      final unused = [
        // Mientras falten por bajar los de una copia restaurada, ninguno.
        if (!await hasPendingRestore())
          ...DriveBackupRules.unusedAttachments(
            attachments: all.where(DriveBackupRules.isAttachment),
            copies: kept,
            uses: uses,
            now: _clock.now(),
          ),
      ];
      final gone = {...extra, ...unused};
      await _drive.delete(email, gone);
      final names = {for (final c in kept) c.name};
      await _writeUses({
        for (final MapEntry(:key, :value) in uses.entries)
          if (names.contains(key)) key: value,
      });
      return all
          .where((c) => !gone.contains(c))
          .fold<int>(0, (sum, c) => sum + c.size);
    } on DriveException {
      return null;
    }
  }

  /// Identifica una clave sin revelar nada de ella: sale de la sal, que va a
  /// la vista en cada archivo cifrado.
  static String _tagOf(BackupKey key) =>
      '${sha256.convert(key.salt)}'.substring(0, 12);

  /// Qué comprobantes usa cada copia de Drive. Si se pierde (otro teléfono),
  /// no se borra ningún comprobante hasta que se renueven las copias.
  Future<File> _usesFile() async =>
      File(p.join((await _paths.workDirectory()).path, 'drive-usos.json'));

  Future<Map<String, Set<String>>> _readUses() async {
    try {
      final json = jsonDecode(
        await (await _usesFile()).readAsString(),
      ) as Map<String, Object?>;
      return {
        for (final MapEntry(:key, :value) in json.entries)
          key: {...(value! as List).cast<String>()},
      };
    } on Object {
      return {};
    }
  }

  Future<void> _writeUses(Map<String, Set<String>> uses) async {
    final file = await _usesFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({for (final e in uses.entries) e.key: e.value.toList()}),
    );
  }

  /// Las copias de los datos, sin los comprobantes sueltos.
  Future<List<DriveCopy>> copies(String? email) async =>
      (await _drive.list(email))
          .where((c) => !DriveBackupRules.isAttachment(c))
          .toList();

  /// Borra copias, y los comprobantes que queden sin usar. Sin ninguna copia,
  /// no queda nada.
  Future<void> deleteCopies(String? email, Iterable<DriveCopy> copies) async {
    await _drive.delete(email, copies);
    final left = await _drive.list(email);
    if (left.every(DriveBackupRules.isAttachment)) {
      await _drive.delete(email, left);
    }
    final used = await _tidy(email);
    final state = await _repo.load();
    if (state.isEnabled && state.email == email) {
      await _repo.save(state.copyWith(usedBytes: used));
    }
  }

  // ------------------------------------ Comprobantes de una copia restaurada

  /// Cambia con cada restauración: la descarga de una anterior se detiene.
  static int _restoreRun = 0;

  Future<File> _pendingFile() async => File(
    p.join((await _paths.workDirectory()).path, 'comprobantes-por-bajar.json'),
  );

  Future<bool> hasPendingRestore() async => (await _pendingFile()).existsSync();

  /// Cuántos faltan por bajar.
  Future<int> pendingRestore() async => (await _readPending())?.$2.length ?? 0;

  /// Anota los comprobantes que hay que bajar de la cuenta [email], para
  /// seguir donde iba si se corta internet o se cierra la app.
  Future<void> keepPendingRestore(
    String? email,
    List<BackupFileEntry> entries,
    BackupKey key,
  ) async {
    _restoreRun++;
    await _repo.saveRestoreKey(key);
    await _writePending(email, entries);
  }

  Future<void> cancelPendingRestore() async {
    _restoreRun++;
    final file = await _pendingFile();
    if (file.existsSync()) await file.delete();
    await _repo.saveRestoreKey(null);
  }

  Future<(String?, List<BackupFileEntry>)?> _readPending() async {
    final file = await _pendingFile();
    if (!file.existsSync()) return null;
    try {
      final json = jsonDecode(await file.readAsString()) as Map;
      return (
        json['email'] as String?,
        [
          for (final e in json['entries'] as List)
            BackupFileEntry.fromJson((e as Map).cast<String, Object?>()),
        ],
      );
    } on Object {
      return null;
    }
  }

  Future<void> _writePending(
    String? email,
    List<BackupFileEntry> entries,
  ) async {
    final file = await _pendingFile();
    await file.parent.create(recursive: true);
    await file.writeAsString(
      jsonEncode({
        'email': email,
        'entries': [for (final e in entries) e.toJson()],
      }),
    );
  }

  /// Baja los que faltan. Devuelve cuántos ya no están en Drive (o llegaron
  /// dañados), o `null` si no había nada pendiente. Si falla internet lanza
  /// [DriveException] y lo que falta queda anotado.
  Future<int?> downloadPending({AttachmentProgress? onProgress}) async {
    final pending = await _readPending();
    final key = await _repo.loadRestoreKey();
    if (pending == null || key == null) {
      await cancelPendingRestore();
      return null;
    }
    final run = _restoreRun;
    final (email, entries) = pending;
    final wanted = await _backups.attachmentNames();
    final there = {for (final c in await _drive.list(email)) c.name: c};
    final attachments = await _paths.attachmentsDirectory();
    final work = Directory(
      p.join((await _paths.workDirectory()).path, 'drive-comprobantes'),
    );
    var lost = 0;
    try {
      await work.create(recursive: true);
      await attachments.create(recursive: true);
      for (final (i, entry) in entries.indexed) {
        if (run != _restoreRun) return null;
        onProgress?.call(i + 1, entries.length);
        final name = p.posix.basename(entry.path);
        final target = File(p.join(attachments.path, name));
        // Un movimiento o un comprobante que ya se eliminó no hace falta.
        if (wanted.contains(name) && !target.existsSync()) {
          final copy =
              there[DriveBackupRules.attachmentName(name, _tagOf(key))];
          if (copy == null ||
              !await _download(email, copy, entry, key, work, target)) {
            lost++;
          }
        }
        if (run != _restoreRun) return null;
        await _writePending(email, entries.sublist(i + 1));
      }
    } finally {
      if (work.existsSync()) await work.delete(recursive: true);
    }
    await cancelPendingRestore();
    return lost;
  }

  Future<bool> _download(
    String? email,
    DriveCopy copy,
    BackupFileEntry entry,
    BackupKey key,
    Directory work,
    File target,
  ) async {
    final encrypted = File(p.join(work.path, 'cifrado'));
    final plain = File(p.join(work.path, 'abierto'));
    await _drive.download(email, copy, encrypted);
    try {
      await _backups.cipher.decryptFileWithKey(encrypted, plain, key);
    } on DomainException {
      return false;
    }
    final found = await describeFile(plain, entry.path);
    if (found.sha256 != entry.sha256) return false;
    await plain.rename(target.path);
    return true;
  }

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
  /// quitar el acceso de Hoymoni en la cuenta de Google. Sin [revoke] (lo usa
  /// la hoja de Google Sheets, D87) no se quita y devuelve `true`.
  Future<bool> deactivate({
    required bool deleteCopies,
    bool revoke = true,
  }) async {
    final email = (await _repo.load()).email;
    if (deleteCopies) {
      await _drive.delete(email, await _drive.list(email));
      await _writeUses(const {});
    }
    await _repo.clear();
    if (email == null || !revoke) return true;
    try {
      await _access.revoke(email).timeout(const Duration(seconds: 20));
      return true;
    } on Object {
      return false;
    }
  }
}

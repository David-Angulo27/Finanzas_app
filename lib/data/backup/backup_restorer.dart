import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:drift/native.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sql;

import '../../domain/backup/backup.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';
import 'app_paths.dart';
import 'backup_cipher.dart';
import 'backup_service.dart';

/// De dónde viene la copia revisada.
enum BackupSource {
  /// `.zip` con manifiesto, base de datos y comprobantes (Fase 9).
  full,

  /// `.sqlite` de las fases 1 a 8: solo la base de datos.
  legacy,
}

/// Resultado de revisar una copia, listo para restaurar si no tiene
/// problemas que lo impidan. Los archivos quedan preparados en [staging].
final class BackupInspection {
  const BackupInspection({
    required this.source,
    required this.encrypted,
    required this.createdAt,
    required this.schemaVersion,
    required this.counts,
    required this.problems,
    required this.staging,
  });

  final BackupSource source;
  final bool encrypted;

  /// Fecha de la copia (no se conoce en las `.sqlite` antiguas).
  final DateTime? createdAt;
  final int? schemaVersion;
  final Map<String, int> counts;
  final List<BackupProblem> problems;
  final Directory staging;

  bool get canRestore => BackupRules.canRestore(problems);
}

typedef DatabaseOpener = AppDatabase Function(File file);

/// Revisa copias y reemplaza los datos de la app por los de una copia.
final class BackupRestorer {
  BackupRestorer(
    this._paths, {
    required this.currentSchemaVersion,
    this.cipher = const BackupCipher(),
    DatabaseOpener? openDatabase,
  }) : _open = openDatabase ?? ((f) => AppDatabase(NativeDatabase(f)));

  final AppPaths _paths;
  final int currentSchemaVersion;
  final BackupCipher cipher;
  final DatabaseOpener _open;

  static const _notABackup = DomainException(
    'El archivo no es una copia de seguridad de Hoymoni.',
  );

  /// Valida [source] sin tocar los datos actuales: descifra (si hace falta),
  /// comprueba huellas, abre la base de datos aparte (actualizándola si es
  /// de una versión anterior) y revisa su integridad y relaciones.
  ///
  /// Lanza [BackupPasswordRequired] si está cifrada y no se dio
  /// [password], y [DomainException] si el archivo no sirve.
  Future<BackupInspection> inspect(File source, {String? password}) async {
    final staging = await _freshStaging();
    var file = source;
    var head = await _head(file);
    var encrypted = false;
    if (BackupCipher.looksEncrypted(head)) {
      if (password == null) {
        // Antes de pedir la contraseña: ¿es una copia que se puede abrir?
        await BackupCipher.checkHeader(source);
        throw const BackupPasswordRequired();
      }
      file = File(p.join(staging.path, 'copia.zip'));
      await cipher.decryptFile(source, file, password);
      encrypted = true;
      head = await _head(file);
    }
    if (_isZip(head)) return _inspectZip(file, staging, encrypted: encrypted);
    if (_isSqlite(head)) {
      await source.copy(p.join(staging.path, BackupManifest.databasePath));
      return _inspectDatabase(
        staging,
        source: BackupSource.legacy,
        encrypted: false,
        createdAt: null,
        problems: const [],
      );
    }
    throw _notABackup;
  }

  Future<BackupInspection> _inspectZip(
    File zip,
    Directory staging, {
    required bool encrypted,
  }) async {
    final input = InputFileStream(zip.path);
    try {
      final archive = ZipDecoder().decodeBuffer(input);
      for (final entry in archive.files) {
        if (!entry.isFile || !BackupRules.isSafeEntry(entry.name)) continue;
        final target = File(
          p.joinAll([staging.path, ...entry.name.split('/')]),
        );
        await target.parent.create(recursive: true);
        final output = OutputFileStream(target.path);
        entry.writeContent(output);
        await output.close();
      }
    } on Object {
      throw const DomainException('El archivo de la copia está dañado.');
    } finally {
      await input.close();
    }
    if (encrypted) await zip.delete();

    final manifestFile = File(
      p.join(staging.path, BackupManifest.manifestPath),
    );
    if (!manifestFile.existsSync()) throw _notABackup;
    final BackupManifest manifest;
    try {
      manifest = BackupManifest.fromJson(
        (jsonDecode(await manifestFile.readAsString()) as Map)
            .cast<String, Object?>(),
      );
    } on Object {
      throw _notABackup;
    }

    BackupInspection result(List<BackupProblem> problems) => BackupInspection(
      source: BackupSource.full,
      encrypted: encrypted,
      createdAt: manifest.createdAt.toLocal(),
      schemaVersion: manifest.schemaVersion,
      counts: manifest.counts,
      problems: problems,
      staging: staging,
    );

    final problems = BackupRules.checkManifest(
      manifest,
      currentSchemaVersion: currentSchemaVersion,
    );
    if (!BackupRules.canRestore(problems)) return result(problems);

    final found = <String, FoundFile>{};
    for (final entry in [manifest.database, ...manifest.attachments]) {
      final file = File(p.joinAll([staging.path, ...entry.path.split('/')]));
      if (!file.existsSync()) continue;
      final actual = await describeFile(file, entry.path);
      found[entry.path] = (size: actual.size, sha256: actual.sha256);
      // Un comprobante alterado no se restaura.
      if (entry != manifest.database &&
          (actual.size != entry.size || actual.sha256 != entry.sha256)) {
        await file.delete();
      }
    }
    final fileProblems = BackupRules.checkFiles(manifest, found);
    if (!BackupRules.canRestore(fileProblems)) {
      return result([...problems, ...fileProblems]);
    }
    return _inspectDatabase(
      staging,
      source: BackupSource.full,
      encrypted: encrypted,
      createdAt: manifest.createdAt.toLocal(),
      // El aviso de comprobantes faltantes sale también al revisar la base
      // de datos; se deja solo ese para no repetirlo.
      problems: [...problems, ...fileProblems.where((p) => p.blocking)],
    );
  }

  Future<BackupInspection> _inspectDatabase(
    Directory staging, {
    required BackupSource source,
    required bool encrypted,
    required DateTime? createdAt,
    required List<BackupProblem> problems,
  }) async {
    final dbFile = File(p.join(staging.path, BackupManifest.databasePath));
    BackupInspection result(
      List<BackupProblem> found, {
      int? version,
      Map<String, int> counts = const {},
    }) => BackupInspection(
      source: source,
      encrypted: encrypted,
      createdAt: createdAt,
      schemaVersion: version,
      counts: counts,
      problems: [...problems, ...found],
      staging: staging,
    );

    // 1. Revisión en bruto, sin abrirla con la app (no la modifica).
    final int version;
    final bool integrityOk;
    try {
      final raw = sql.sqlite3.open(dbFile.path, mode: sql.OpenMode.readOnly);
      try {
        version = raw.userVersion;
        integrityOk =
            raw.select('PRAGMA integrity_check').first.values.first == 'ok';
      } finally {
        raw.close();
      }
    } on Object {
      throw const DomainException('La base de datos de la copia está dañada.');
    }
    final schema = BackupRules.checkSchema(version, currentSchemaVersion);
    if (!BackupRules.canRestore(schema)) {
      return result(schema, version: version);
    }
    if (!integrityOk) {
      return result(
        BackupRules.checkDatabase(
          integrityOk: false,
          foreignKeyViolations: 0,
          attachmentsWithoutFile: 0,
        ),
        version: version,
      );
    }

    // 2. Abrirla con la app: si es de una versión anterior, se actualiza aquí
    // (en la copia de trabajo, no en los datos actuales).
    final db = _open(dbFile);
    try {
      final violations = await db
          .customSelect('PRAGMA foreign_key_check')
          .get();
      final counts = await countRecords(db);
      final names = await db
          .customSelect('SELECT file_name FROM attachments')
          .get();
      final attachmentsDir = p.join(
        staging.path,
        BackupManifest.attachmentsFolder,
      );
      final missing = names
          .map((r) => r.read<String>('file_name'))
          .where((n) => !File(p.join(attachmentsDir, n)).existsSync())
          .length;
      return result(
        BackupRules.checkDatabase(
          integrityOk: true,
          foreignKeyViolations: violations.length,
          attachmentsWithoutFile: missing,
        ),
        version: version,
        counts: counts,
      );
    } on DomainException {
      rethrow;
    } on Object catch (e) {
      throw DomainException(
        'No se pudo abrir la copia con esta versión de la app ($e).',
      );
    } finally {
      await db.close();
    }
  }

  /// Reemplaza la base de datos y los comprobantes por los de [inspection].
  /// La base de datos de la app debe estar cerrada. Si algo falla, deja
  /// todo como estaba.
  Future<void> replaceData(BackupInspection inspection) async {
    if (!inspection.canRestore) {
      throw const DomainException('Esta copia no se puede restaurar.');
    }
    final staging = inspection.staging;
    final stagedDb = File(p.join(staging.path, BackupManifest.databasePath));
    final stagedAttachments = Directory(
      p.join(staging.path, BackupManifest.attachmentsFolder),
    );
    final dbFile = await _paths.databaseFile();
    final attachments = await _paths.attachmentsDirectory();
    final oldDb = File('${dbFile.path}.anterior');
    final oldAttachments = Directory('${attachments.path}.anterior');
    final newDb = File('${dbFile.path}.nueva');

    // Restos de un intento interrumpido.
    for (final f in [oldDb, newDb]) {
      if (f.existsSync()) await f.delete();
    }
    if (oldAttachments.existsSync()) {
      await oldAttachments.delete(recursive: true);
    }

    await dbFile.parent.create(recursive: true);
    await stagedDb.copy(newDb.path);
    var movedDb = false;
    var movedAttachments = false;
    try {
      if (dbFile.existsSync()) {
        await dbFile.rename(oldDb.path);
        movedDb = true;
      }
      for (final suffix in ['-wal', '-shm', '-journal']) {
        final f = File('${dbFile.path}$suffix');
        if (f.existsSync()) await f.delete();
      }
      await newDb.rename(dbFile.path);

      if (attachments.existsSync()) {
        await attachments.rename(oldAttachments.path);
        movedAttachments = true;
      }
      if (stagedAttachments.existsSync()) {
        await _moveDirectory(stagedAttachments, attachments);
      } else {
        await attachments.create(recursive: true);
      }
    } on Object {
      if (movedDb) {
        if (dbFile.existsSync()) await dbFile.delete();
        await oldDb.rename(dbFile.path);
      }
      if (movedAttachments) {
        if (attachments.existsSync()) {
          await attachments.delete(recursive: true);
        }
        await oldAttachments.rename(attachments.path);
      }
      if (newDb.existsSync()) await newDb.delete();
      rethrow;
    }

    // Lo anterior ya quedó en la copia automática previa.
    if (oldDb.existsSync()) await oldDb.delete();
    if (oldAttachments.existsSync()) {
      await oldAttachments.delete(recursive: true);
    }
    if (staging.existsSync()) await staging.delete(recursive: true);
  }

  /// Borra la carpeta de revisión (al cancelar).
  Future<void> discard(BackupInspection inspection) async {
    if (inspection.staging.existsSync()) {
      await inspection.staging.delete(recursive: true);
    }
  }

  Future<Directory> _freshStaging() async {
    final dir = Directory(
      p.join((await _paths.workDirectory()).path, 'revisar'),
    );
    if (dir.existsSync()) await dir.delete(recursive: true);
    return dir.create(recursive: true);
  }

  static Future<void> _moveDirectory(Directory from, Directory to) async {
    try {
      await from.rename(to.path);
    } on FileSystemException {
      // Distinto sistema de archivos: copiar y borrar.
      await to.create(recursive: true);
      for (final f in from.listSync().whereType<File>()) {
        await f.copy(p.join(to.path, p.basename(f.path)));
      }
      await from.delete(recursive: true);
    }
  }

  static Future<List<int>> _head(File file) async {
    final raf = await file.open();
    try {
      return await raf.read(16);
    } finally {
      await raf.close();
    }
  }

  static bool _isZip(List<int> head) =>
      head.length >= 4 &&
      head[0] == 0x50 &&
      head[1] == 0x4B &&
      head[2] == 0x03 &&
      head[3] == 0x04;

  static bool _isSqlite(List<int> head) =>
      head.length >= 16 &&
      String.fromCharCodes(head.sublist(0, 15)) == 'SQLite format 3';
}

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:archive/archive_io.dart';
import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart';
import 'package:path/path.dart' as p;

import '../../core/clock.dart';
import '../../domain/backup/backup.dart';
import '../database/app_database.dart';
import 'app_paths.dart';
import 'backup_cipher.dart';

/// Una copia recién creada. [missingAttachments] son los comprobantes que no
/// se pudieron incluir porque su archivo ya no está en el teléfono.
typedef CreatedBackup = ({File file, int missingAttachments});

/// Dónde quedan los comprobantes de una copia (D84).
enum AttachmentsPlace {
  /// Dentro del archivo.
  inside,

  /// En ninguna parte: la persona no quiso incluirlos.
  nowhere,

  /// Aparte, en su Google Drive, cifrados uno a uno.
  drive,
}

/// Crea copias de seguridad completas (D45): un `.zip` con `manifest.json`,
/// la base de datos (`VACUUM INTO`: consistente aunque la app esté en uso,
/// con todos los registros, IDs y relaciones) y los archivos de los
/// comprobantes. Con contraseña, el `.zip` se cifra entero (`.cifrado`).
final class BackupService {
  BackupService(
    this._db,
    this._paths,
    this._clock, {
    this.cipher = const BackupCipher(),
  });

  final AppDatabase _db;
  final AppPaths _paths;
  final Clock _clock;
  final BackupCipher cipher;

  /// Crea la copia en [directory] y la devuelve, cifrada con [password] o con
  /// [key]. [workName]: la carpeta de trabajo, distinta para la copia que se
  /// hace con la app cerrada. Una copia sin los comprobantes dentro igual dice
  /// cuáles son, para no borrar los del teléfono al restaurarla.
  Future<CreatedBackup> createBackup(
    Directory directory, {
    String? password,
    BackupKey? key,
    AttachmentsPlace place = AttachmentsPlace.inside,
    String workName = 'crear',
  }) async {
    final plain = password == null && key == null;
    final now = _clock.now();
    final name = '${BackupRules.fileNamePrefix}-${_stamp(now)}';
    final work = await _freshWorkFolder(workName);
    try {
      final dbCopy = File(p.join(work.path, BackupManifest.databasePath));
      await _db.customStatement('VACUUM INTO ?', [dbCopy.path]);

      final attachmentsDir = await _paths.attachmentsDirectory();
      final attachments = <(File, BackupFileEntry)>[];
      var missing = 0;
      final rows = await _db
          .customSelect('SELECT file_name FROM attachments ORDER BY file_name')
          .get();
      for (final row in rows) {
        final fileName = row.read<String>('file_name');
        final file = File(p.join(attachmentsDir.path, fileName));
        if (!BackupRules.isSafeFileName(fileName) || !file.existsSync()) {
          missing++;
          continue;
        }
        attachments.add((
          file,
          await describeFile(
            file,
            '${BackupManifest.attachmentsFolder}/$fileName',
          ),
        ));
      }

      final inside = place == AttachmentsPlace.inside;
      final entries = [for (final (_, entry) in attachments) entry];
      final manifest = BackupManifest(
        formatVersion: BackupManifest.formatVersionFor(
          hasOutside: !inside && entries.isNotEmpty,
        ),
        schemaVersion: _db.schemaVersion,
        createdAt: now.toUtc(),
        database: await describeFile(dbCopy, BackupManifest.databasePath),
        attachments: inside ? entries : const [],
        outside: inside ? const [] : entries,
        outsideInDrive: place == AttachmentsPlace.drive,
        counts: await countRecords(_db),
      );

      await directory.create(recursive: true);
      final zip = File(p.join(plain ? directory.path : work.path, '$name.zip'));
      if (zip.existsSync()) await zip.delete();
      await _writeZip(zip, manifest, dbCopy, inside ? attachments : const []);
      if (plain) return (file: zip, missingAttachments: missing);

      final encrypted = File(p.join(directory.path, '$name.cifrado'));
      if (encrypted.existsSync()) await encrypted.delete();
      await cipher.encryptFileWithKey(
        zip,
        encrypted,
        key ?? await cipher.deriveKey(password!),
      );
      return (file: encrypted, missingAttachments: missing);
    } finally {
      if (work.existsSync()) await work.delete(recursive: true);
    }
  }

  /// Copia automática de los datos actuales antes de restaurar otra (sin
  /// contraseña: no sale del teléfono). Se guardan las últimas
  /// [BackupRules.safetyCopiesKept].
  Future<File> createSafetyCopy() async {
    final dir = await _safetyFolder();
    final (:file, missingAttachments: _) = await createBackup(dir);
    final copies = await safetyCopies();
    for (final old in BackupRules.safetyCopiesToDelete(copies)) {
      await old.delete();
    }
    // Solo la más reciente lleva los comprobantes que siguen en el teléfono:
    // pesan mucho más que los datos (D84).
    for (final old in await safetyCopies()) {
      if (old.path == file.path) continue;
      try {
        await _dropAttachments(old);
      } on Object {
        // Se queda como estaba: ocupa más, pero sirve.
      }
    }
    return file;
  }

  static Future<void> _writeZip(
    File zip,
    BackupManifest manifest,
    File database,
    List<(File, BackupFileEntry)> attachments,
  ) async {
    final bytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
    );
    final encoder = ZipFileEncoder()..create(zip.path);
    encoder.addArchiveFile(
      ArchiveFile(BackupManifest.manifestPath, bytes.length, bytes),
    );
    await encoder.addFile(database, BackupManifest.databasePath);
    for (final (file, entry) in attachments) {
      // Una foto o un PDF ya vienen comprimidos.
      await encoder.addFile(file, entry.path, ZipFileEncoder.STORE);
    }
    await encoder.close();
  }

  /// Rehace [zip] sin los comprobantes que siguen iguales en el teléfono, que
  /// pasan a estar por fuera. Los que ya no están (se restauró otra copia, o
  /// se eliminaron) se quedan dentro: es el único lugar donde quedan.
  Future<void> _dropAttachments(File zip) async {
    final work = await _freshWorkFolder('aligerar');
    final input = InputFileStream(zip.path);
    try {
      final archive = ZipDecoder().decodeBuffer(input);
      final manifest = BackupManifest.fromJson(
        (jsonDecode(
          utf8.decode(
            archive.findFile(BackupManifest.manifestPath)!.content as List<int>,
          ),
        ) as Map).cast<String, Object?>(),
      );
      if (manifest.attachments.isEmpty) return;
      final phone = (await _paths.attachmentsDirectory()).path;
      final out = <BackupFileEntry>[];
      final stay = <(File, BackupFileEntry)>[];
      for (final entry in manifest.attachments) {
        final name = p.posix.basename(entry.path);
        if (await _isSame(File(p.join(phone, name)), entry)) {
          out.add(entry);
          continue;
        }
        final file = File(p.join(work.path, 'dentro', name));
        await file.parent.create(recursive: true);
        final output = OutputFileStream(file.path);
        archive.findFile(entry.path)!.writeContent(output);
        await output.close();
        stay.add((file, entry));
      }
      if (out.isEmpty) return;
      final dbCopy = File(p.join(work.path, BackupManifest.databasePath));
      final output = OutputFileStream(dbCopy.path);
      archive.findFile(BackupManifest.databasePath)!.writeContent(output);
      await output.close();
      final light = File(p.join(work.path, 'copia.zip'));
      await _writeZip(
        light,
        BackupManifest(
          formatVersion: BackupManifest.formatVersionFor(hasOutside: true),
          schemaVersion: manifest.schemaVersion,
          createdAt: manifest.createdAt,
          database: manifest.database,
          attachments: [for (final (_, entry) in stay) entry],
          outside: [...manifest.outside, ...out],
          counts: manifest.counts,
        ),
        dbCopy,
        stay,
      );
      await input.close();
      // Cambiarla de una vez: a medias no serviría ninguna de las dos.
      await (await light.copy('${zip.path}.nueva')).rename(zip.path);
    } finally {
      await input.close();
      if (work.existsSync()) await work.delete(recursive: true);
    }
  }

  /// [file] es el mismo que guardó la copia.
  static Future<bool> _isSame(File file, BackupFileEntry entry) async =>
      file.existsSync() &&
      await file.length() == entry.size &&
      (await describeFile(file, entry.path)).sha256 == entry.sha256;

  /// Lo que pesaría una copia: los datos, y los comprobantes aparte.
  Future<({int data, int attachments})> sizes() async {
    final page = await _db
        .customSelect(
          'SELECT page_size * (page_count - (SELECT COUNT(*) '
          'FROM sqlite_schema WHERE rootpage > 0)) AS n '
          'FROM pragma_page_count(), pragma_page_size()',
        )
        .getSingle();
    final files = await _db
        .customSelect(
          'SELECT COALESCE(SUM(size_bytes), 0) AS n '
          'FROM attachments',
        )
        .getSingle();
    return (
      // La base de datos se comprime: más o menos, a la tercera parte. La
      // primera página de cada tabla suele ir casi vacía y no pesa.
      data: 10 * 1024 + max(0, page.read<int>('n')) ~/ 3,
      attachments: files.read<int>('n'),
    );
  }

  /// Los archivos que nombran los comprobantes de los movimientos, estén o no.
  Future<Set<String>> attachmentNames() async => {
    for (final r
        in await _db.customSelect('SELECT file_name FROM attachments').get())
      r.read<String>('file_name'),
  };

  /// Los comprobantes que hay en el teléfono.
  Future<List<File>> attachmentFiles() async {
    final dir = await _paths.attachmentsDirectory();
    final rows = await _db
        .customSelect('SELECT file_name FROM attachments ORDER BY file_name')
        .get();
    return [
      for (final r in rows)
        if (File(p.join(dir.path, r.read<String>('file_name'))) case final file
            when BackupRules.isSafeFileName(p.basename(file.path)) &&
                file.existsSync())
          file,
    ];
  }

  /// Copias automáticas, de la más nueva a la más vieja.
  Future<List<File>> safetyCopies() async {
    final dir = await _safetyFolder();
    if (!dir.existsSync()) return const [];
    final files =
        dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.zip'))
            .toList()
          // El nombre lleva la fecha (aaaammdd-hhmmss): ordenar por nombre
          // es ordenar por fecha.
          ..sort((a, b) => p.basename(b.path).compareTo(p.basename(a.path)));
    return files;
  }

  Future<Map<String, int>> currentCounts() => countRecords(_db);

  Future<Directory> _safetyFolder() async =>
      Directory(p.join((await _paths.workDirectory()).path, 'previas'));

  Future<Directory> _freshWorkFolder(String name) async {
    final dir = Directory(p.join((await _paths.workDirectory()).path, name));
    if (dir.existsSync()) await dir.delete(recursive: true);
    return dir.create(recursive: true);
  }

  static String _stamp(DateTime t) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${t.year}${two(t.month)}${two(t.day)}-'
        '${two(t.hour)}${two(t.minute)}${two(t.second)}';
  }
}

/// Tamaño y huella SHA-256 de un archivo.
Future<BackupFileEntry> describeFile(File file, String path) async {
  final digest = await crypto.sha256.bind(file.openRead()).first;
  return BackupFileEntry(
    path: path,
    size: await file.length(),
    sha256: digest.toString(),
  );
}

/// Registros por tipo ([BackupCounts]) de una base de datos ya migrada.
Future<Map<String, int>> countRecords(GeneratedDatabase db) async {
  Future<int> count(String from) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $from').getSingle())
          .read<int>('n');
  return {
    BackupCounts.accounts: await count(
      "accounts WHERE kind IN ('cash', 'bank', 'savings', 'checking', "
      "'wallet')",
    ),
    BackupCounts.debitCards: await count('debit_cards'),
    BackupCounts.cards: await count("accounts WHERE kind = 'creditCard'"),
    BackupCounts.loans: await count("accounts WHERE kind = 'bankLoan'"),
    BackupCounts.transactions: await count(
      'transactions WHERE deleted_at IS NULL',
    ),
    BackupCounts.categories: await count('categories'),
    BackupCounts.people: await count('people'),
    BackupCounts.debts: await count(
      "accounts WHERE kind IN ('personPayable', 'personReceivable')",
    ),
    BackupCounts.budgets: await count('budgets'),
    BackupCounts.recurring: await count('recurring_rules'),
    BackupCounts.attachments: await count('attachments'),
  };
}

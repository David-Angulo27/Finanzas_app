import 'dart:convert';
import 'dart:io';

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
  /// hace con la app cerrada.
  Future<CreatedBackup> createBackup(
    Directory directory, {
    String? password,
    BackupKey? key,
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

      final manifest = BackupManifest(
        formatVersion: BackupManifest.currentFormatVersion,
        schemaVersion: _db.schemaVersion,
        createdAt: now.toUtc(),
        database: await describeFile(dbCopy, BackupManifest.databasePath),
        attachments: [for (final (_, entry) in attachments) entry],
        counts: await countRecords(_db),
      );

      await directory.create(recursive: true);
      final zip = File(p.join(plain ? directory.path : work.path, '$name.zip'));
      if (zip.existsSync()) await zip.delete();
      final manifestBytes = utf8.encode(
        const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
      );
      final encoder = ZipFileEncoder()..create(zip.path);
      encoder.addArchiveFile(
        ArchiveFile(
          BackupManifest.manifestPath,
          manifestBytes.length,
          manifestBytes,
        ),
      );
      await encoder.addFile(dbCopy, BackupManifest.databasePath);
      for (final (file, entry) in attachments) {
        await encoder.addFile(file, entry.path);
      }
      await encoder.close();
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
    return file;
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

import 'dart:async';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/backup/backup_cipher.dart';
import 'package:finanzas_app/data/backup/backup_restorer.dart';
import 'package:finanzas_app/data/backup/backup_service.dart';
import 'package:finanzas_app/data/backup/drive_backup_repository.dart';
import 'package:finanzas_app/data/backup/drive_backup_service.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_attachment_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/domain/backup/drive_backup.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/attachment_fakes.dart';
import '../helpers/fake_drive.dart';
import '../helpers/test_database.dart';

const password = 'clave-inventada-77';
const cipher = BackupCipher(iterations: 1000);

/// Cada copia lleva en el nombre la hora en que se hizo.
final class TickingClock implements Clock {
  DateTime _now = DateTime(2026, 12, 19, 10);

  @override
  DateTime now() => _now = _now.add(const Duration(seconds: 1));
}

/// Un teléfono de mentira, con su base de datos y sus carpetas.
final class Phone {
  Phone(this.root, this.clock) {
    paths = AppPaths(
      databaseFile: () async => dbFile,
      attachmentsDirectory: () async => attachmentsDir,
      workDirectory: () async => Directory(p.join(root.path, 'respaldos')),
      exportDirectory: () async => Directory(p.join(root.path, 'cache')),
    );
    open();
  }

  final Directory root;
  final Clock clock;
  final store = MemorySecureStore();
  late final AppPaths paths;
  late AppDatabase db;

  File get dbFile => File(p.join(root.path, 'finanzas.sqlite'));
  Directory get attachmentsDir => Directory(p.join(root.path, 'comprobantes'));
  DriveBackupRepository get driveRepo => DriveBackupRepository(store);
  BackupService get backups => BackupService(db, paths, clock, cipher: cipher);
  DriftLedgerRepository get ledger => DriftLedgerRepository(db);
  DriftAttachmentRepository get attachments =>
      DriftAttachmentRepository(db, () async => attachmentsDir);
  BackupRestorer get restorer => BackupRestorer(
    paths,
    currentSchemaVersion: AppDatabase.currentSchemaVersion,
    cipher: cipher,
  );
  DriveBackupService drive(FakeDriveFiles files) => DriveBackupService(
    backups,
    driveRepo,
    FakeDriveAccess()..allowed = true,
    files,
    paths,
    clock,
  );

  void open() => db = AppDatabase(
    DatabaseConnection(NativeDatabase(dbFile), closeStreamsSynchronously: true),
  );

  /// Un gasto con un comprobante de [size] bytes. Devuelve su id.
  Future<String> spend(String description, int size) async {
    final account = (await DriftAccountRepository(
      db,
    ).watchBalances().first).first.account.id;
    final category = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Compras').id;
    final id = await ledger.record(
      ExpenseDraft(
        date: LocalDate(2026, 12, 1),
        amount: Money.major(1000, 'COP'),
        accountId: account,
        categoryId: category,
        description: description,
      ),
    );
    await attachments.add(
      id,
      pickedFile(
        Directory(p.join(root.path, 'elegidos')),
        bytes: List.generate(size, (i) => (i * 7 + size) % 256),
      ),
    );
    return id;
  }

  Future<void> restore(BackupInspection inspection) async {
    await db.close();
    await restorer.replaceData(inspection);
    open();
  }

  /// Los comprobantes de los movimientos, y cuáles tienen su archivo.
  Future<Map<String, bool>> files() async => {
    for (final s in await attachments.watchAll().first)
      s.title: File(await attachments.pathOf(s.attachment)).existsSync(),
  };
}

/// Copias con y sin comprobantes, y en dos partes en Drive (D84).
void main() {
  late Directory root;
  late TickingClock clock;
  late Phone phone;
  final others = <Phone>[];

  Phone another() {
    final dir = Directory(p.join(root.path, 'otro-${others.length}'))
      ..createSync();
    final phone = Phone(dir, clock);
    others.add(phone);
    return phone;
  }

  setUp(() async {
    root = Directory.systemTemp.createTempSync('copia_comprobantes');
    clock = TickingClock();
    phone = Phone(Directory(p.join(root.path, 'mio'))..createSync(), clock);
    await fundCash(phone.db);
  });
  tearDown(() async {
    for (final p in [phone, ...others]) {
      await p.db.close();
    }
    others.clear();
    root.deleteSync(recursive: true);
  });

  Directory out() => Directory(p.join(root.path, 'salida'));

  group('La copia a mano', () {
    test('con comprobantes, los recupera en otro teléfono', () async {
      await phone.spend('Café', 3000);
      final copy = await phone.backups.createBackup(out(), password: password);
      final other = another();
      final i = await other.restorer.inspect(copy.file, password: password);
      expect(i.kept, 0);
      expect(i.inDrive, isEmpty);
      expect(i.problems, isEmpty);
      await other.restore(i);
      expect(await other.files(), {'Café': true});
    });

    test('sin ellos pesa menos, y no borra los del teléfono', () async {
      await phone.spend('Café', 300000);
      final full = await phone.backups.createBackup(out(), password: password);
      final light = await phone.backups.createBackup(
        Directory(p.join(root.path, 'ligera')),
        password: password,
        place: AttachmentsPlace.nowhere,
      );
      final saved = full.file.lengthSync() - light.file.lengthSync();
      expect(saved, greaterThan(250000));

      // Después de la copia: otro gasto, y se elimina todo lo anterior.
      await phone.spend('Posterior', 500);
      final i = await phone.restorer.inspect(light.file, password: password);
      expect(i.canRestore, isTrue);
      expect(i.kept, 1);
      expect(i.problems, isEmpty);
      await phone.restore(i);
      // El de la copia se conserva; el de un movimiento que ya no está, no.
      expect(await phone.files(), {'Café': true});
      expect(phone.attachmentsDir.listSync(), hasLength(1));
    });

    test('sin ellos, en otro teléfono, avisa que faltan', () async {
      await phone.spend('Café', 3000);
      final copy = await phone.backups.createBackup(
        out(),
        place: AttachmentsPlace.nowhere,
      );
      final other = another();
      final i = await other.restorer.inspect(copy.file);
      expect(i.canRestore, isTrue);
      expect(i.problems.single.message, startsWith('1 comprobante no viene'));
      await other.restore(i);
      expect(await other.files(), {'Café': false});
    });

    test('si falla el reemplazo, los comprobantes del teléfono siguen en su '
        'sitio', () async {
      await phone.spend('Uno', 100);
      final copy = await phone.backups.createBackup(
        out(),
        place: AttachmentsPlace.nowhere,
      );
      await phone.spend('Dos', 200);
      final i = await phone.restorer.inspect(copy.file);
      // Después de conservar el primero, este falla: en la carpeta nueva no
      // existe "sub".
      File(p.join(phone.attachmentsDir.path, 'sub', 'x.jpg'))
        ..createSync(recursive: true)
        ..writeAsStringSync('x');
      final broken = BackupInspection(
        source: i.source,
        encrypted: i.encrypted,
        createdAt: i.createdAt,
        counts: i.counts,
        problems: i.problems,
        staging: i.staging,
        attachmentNames: {...i.attachmentNames, 'sub/x.jpg'},
      );
      await phone.db.close();
      await expectLater(
        phone.restorer.replaceData(broken),
        throwsA(isA<FileSystemException>()),
      );
      phone.open();
      final files = await phone.files();
      expect(files, {'Uno': true, 'Dos': true});
    });

    test('lo que pesaría, con y sin comprobantes', () async {
      final before = await phone.backups.sizes();
      expect(before.attachments, 0);
      await phone.spend('Café', 300000);
      final sizes = await phone.backups.sizes();
      expect(sizes.attachments, 300000);
      final light = await phone.backups.createBackup(
        out(),
        place: AttachmentsPlace.nowhere,
      );
      // Es una aproximación: del mismo orden.
      final real = light.file.lengthSync();
      expect(sizes.data, inInclusiveRange(real ~/ 4, real * 4));
    });
  });

  test('de las copias antes de restaurar, solo la más nueva lleva los '
      'comprobantes', () async {
    await phone.spend('Café', 5000);
    for (final hour in [10, 11, 12]) {
      await BackupService(
        phone.db,
        phone.paths,
        FixedClock(DateTime(2026, 12, 19, hour)),
      ).createSafetyCopy();
    }
    final copies = await phone.backups.safetyCopies();
    int inside(File f) => ZipDecoder()
        .decodeBytes(f.readAsBytesSync())
        .files
        .where((e) => e.name.startsWith('comprobantes/'))
        .length;
    expect(copies.map(inside), [1, 0, 0]);
    // Las aligeradas siguen sirviendo.
    for (final c in copies) {
      final i = await phone.restorer.inspect(c);
      expect(i.canRestore, isTrue);
      expect(i.problems, isEmpty);
      expect(i.kept, c == copies.first ? 0 : 1);
    }
  });

  test('restaurar dos copias seguidas no pierde los comprobantes de antes '
      'de la primera', () async {
    await phone.spend('Café', 5000);
    final other = another();
    await fundCash(other.db);
    await other.spend('Pan', 600);
    final (:file, missingAttachments: _) = await other.backups.createBackup(
      out(),
      password: password,
    );
    for (var i = 0; i < 2; i++) {
      await phone.backups.createSafetyCopy();
      await phone.restore(
        await phone.restorer.inspect(file, password: password),
      );
    }
    expect(await phone.files(), {'Pan': true});

    // La copia de antes de la primera sigue teniendo el suyo.
    final first = (await phone.backups.safetyCopies()).last;
    await phone.restore(await phone.restorer.inspect(first));
    expect(await phone.files(), {'Café': true});
  });

  group('En Drive, en dos partes', () {
    late FakeDriveFiles drive;
    late DriveBackupService service;

    setUp(() async {
      drive = FakeDriveFiles()..time = DateTime(2026, 12, 1);
      service = phone.drive(drive);
      await service.activate(
        email: driveEmail,
        password: password,
        frequency: DriveFrequency.weekly,
        wifiOnly: true,
      );
    });
    List<DriveCopy> attachmentsIn(FakeDriveFiles d) =>
        d.files.keys.where(DriveBackupRules.isAttachment).toList();

    test('cada comprobante se sube cifrado y una sola vez', () async {
      await phone.spend('Café', 5000);
      final seen = <(int, int)>[];
      expect(await service.run(onProgress: (a, b) => seen.add((a, b))), isNull);
      expect(seen, [(1, 1)]);
      expect(attachmentsIn(drive), hasLength(1));
      expect(await service.copies(driveEmail), hasLength(1));
      for (final bytes in drive.files.values) {
        expect(BackupCipher.looksEncrypted(bytes), isTrue);
      }
      // El nombre no dice nada del archivo.
      expect(
        attachmentsIn(drive).single.name,
        matches(RegExp(r'^hoymoni-comprobante-[0-9a-f-]+\.[0-9a-f]{12}$')),
      );

      seen.clear();
      await phone.spend('Pan', 600);
      await service.run(onProgress: (a, b) => seen.add((a, b)));
      await service.run(onProgress: (a, b) => seen.add((a, b)));
      expect(seen, [(1, 1)]);
      expect(attachmentsIn(drive), hasLength(2));
      final state = await phone.driveRepo.load();
      expect(
        state.usedBytes,
        drive.files.values.fold<int>(0, (s, b) => s + b.length),
      );
      expect(state.pendingAttachments, 0);
    });

    test('en otro teléfono: primero los datos y después los '
        'comprobantes', () async {
      await phone.spend('Café', 5000);
      await phone.spend('Pan', 600);
      await service.run();

      final other = another();
      final theirs = other.drive(drive);
      final copy = (await theirs.copies(driveEmail)).single;
      final file = await theirs.download(driveEmail, copy);
      final i = await other.restorer.inspect(file, password: password);
      expect((i.kept, i.inDrive.length), (0, 2));
      expect(i.problems, isEmpty);
      await other.restore(i);
      expect(await other.files(), {'Café': false, 'Pan': false});

      final restoring = other.drive(drive);
      await restoring.keepPendingRestore(driveEmail, i.inDrive, i.key!);
      expect(await restoring.pendingRestore(), 2);
      // Se corta internet: lo que falta sigue anotado.
      drive.problem = DriveProblem.offline;
      await expectLater(
        restoring.downloadPending(),
        throwsA(isA<DriveException>()),
      );
      expect(await restoring.pendingRestore(), 2);
      drive.problem = null;
      expect(await other.drive(drive).downloadPending(), 0);
      expect(await other.files(), {'Café': true, 'Pan': true});
      expect(await restoring.hasPendingRestore(), isFalse);
      expect(other.store.values, isEmpty);
      for (final s in await other.attachments.watchAll().first) {
        final mine = File(
          p.join(phone.attachmentsDir.path, s.attachment.fileName),
        );
        final theirFile = File(await other.attachments.pathOf(s.attachment));
        expect(theirFile.readAsBytesSync(), mine.readAsBytesSync());
      }
    });

    test('los que ya están en el teléfono no se bajan', () async {
      await phone.spend('Café', 5000);
      await service.run();
      final copy = (await service.copies(driveEmail)).single;
      final i = await phone.restorer.inspect(
        await service.download(driveEmail, copy),
        password: password,
      );
      expect(i.kept, 1);
      expect(i.inDrive, isEmpty);
    });

    test('uno que ya no está en Drive, o llegó dañado, se cuenta', () async {
      await phone.spend('Café', 5000);
      await phone.spend('Pan', 600);
      await service.run();
      final other = another();
      final theirs = other.drive(drive);
      final i = await other.restorer.inspect(
        await theirs.download(
          driveEmail,
          (await theirs.copies(driveEmail)).single,
        ),
        password: password,
      );
      await other.restore(i);
      final [a, b] = attachmentsIn(drive);
      drive.files.remove(a);
      drive.files[b]![60] ^= 1;
      final restoring = other.drive(drive);
      await restoring.keepPendingRestore(driveEmail, i.inDrive, i.key!);
      expect(await restoring.downloadPending(), 2);
      expect(await other.files(), {'Café': false, 'Pan': false});
      expect(other.attachmentsDir.listSync(), isEmpty);
    });

    test('un comprobante eliminado sale de Drive cuando ya no lo usa ninguna '
        'de las 5 copias', () async {
      final id = await phone.spend('Café', 5000);
      await phone.spend('Pan', 600);
      await service.run();
      final a = (await phone.attachments.watch(id).first).single;
      await phone.attachments.delete([a.id]);
      for (var i = 0; i < 4; i++) {
        await service.run();
      }
      expect(attachmentsIn(drive), hasLength(2));
      await service.run();
      expect(attachmentsIn(drive), hasLength(1));
      expect(await service.copies(driveEmail), hasLength(5));
    });

    test('con otra contraseña se suben otra vez, y los viejos salen con sus '
        'copias', () async {
      await phone.spend('Café', 5000);
      await service.run();
      await service.activate(
        email: driveEmail,
        password: 'otra-inventada-88',
        frequency: DriveFrequency.weekly,
        wifiOnly: true,
      );
      await service.run();
      expect(attachmentsIn(drive), hasLength(2));
      for (var i = 0; i < 4; i++) {
        await service.run();
      }
      expect(attachmentsIn(drive), hasLength(1));
    });

    test('si no se sabe qué usa una copia vieja, no se borra nada', () async {
      final id = await phone.spend('Café', 5000);
      await service.run();
      File(p.join(phone.root.path, 'respaldos', 'drive-usos.json'))
          .deleteSync();
      final a = (await phone.attachments.watch(id).first).single;
      await phone.attachments.delete([a.id]);
      for (var i = 0; i < 4; i++) {
        await service.run();
      }
      expect(attachmentsIn(drive), hasLength(1));
      // Ya no queda ninguna de aquella época.
      await service.run();
      expect(attachmentsIn(drive), isEmpty);
    });

    test('si no caben, los datos se guardan igual y lo dice', () async {
      await phone.spend('Café', 5000);
      await phone.spend('Pan', 600);
      final full = _FullForAttachments()..time = DateTime(2026, 12, 1);
      expect(await phone.drive(full).run(), isNull);
      expect(full.files, hasLength(1));
      final state = await phone.driveRepo.load();
      expect(
        (state.pendingAttachments, state.attachmentsProblem, state.failures),
        (2, DriveProblem.storageFull, 0),
      );
      expect(state.lastSuccessAt, isNotNull);

      // El reintento con la app cerrada no hace otra copia de los datos.
      full.hasSpace = true;
      expect(await phone.drive(full).run(inBackground: true), isNull);
      expect(attachmentsIn(full), hasLength(2));
      expect(await phone.drive(full).copies(driveEmail), hasLength(1));
      expect((await phone.driveRepo.load()).pendingAttachments, 0);
    });

    test('si Android cierra la app mientras suben los comprobantes, la copia '
        'ya cuenta, y el reintento sube lo que falta', () async {
      await phone.spend('Café', 5000);
      await phone.spend('Pan', 600);
      final stuck = _StuckOnAttachments()..time = DateTime(2026, 12, 1);
      unawaited(phone.drive(stuck).run());
      await stuck.reached.future;
      final state = await phone.driveRepo.load();
      expect(
        (state.lastSuccessAt != null, state.failures, state.pendingAttachments),
        (true, 0, 2),
      );

      // La próxima, con la app cerrada, no rehace la copia de los datos.
      stuck.isStuck = false;
      expect(await phone.drive(stuck).run(inBackground: true), isNull);
      expect(attachmentsIn(stuck), hasLength(2));
      expect(await phone.drive(stuck).copies(driveEmail), hasLength(1));
      expect((await phone.driveRepo.load()).pendingAttachments, 0);
    });

    test('sin incluir comprobantes, solo se suben los datos', () async {
      await phone.spend('Café', 5000);
      await phone.driveRepo.save(
        (await phone.driveRepo.load()).copyWith(includeAttachments: false),
      );
      await service.run();
      expect(attachmentsIn(drive), isEmpty);
      final i = await phone.restorer.inspect(
        await service.download(
          driveEmail,
          (await service.copies(driveEmail)).single,
        ),
        password: password,
      );
      expect((i.kept, i.canRestore), (1, true));
    });

    test('borrar todas las copias no deja comprobantes sueltos', () async {
      await phone.spend('Café', 5000);
      await service.run();
      await service.deleteCopies(driveEmail, await service.copies(driveEmail));
      expect(drive.files, isEmpty);
      expect((await phone.driveRepo.load()).usedBytes, 0);
    });

    test('los datos van antes que los comprobantes', () async {
      await phone.spend('Café', 5000);
      await service.run();
      final byTime = drive.files.keys.toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      expect(byTime.map(DriveBackupRules.isAttachment), [false, true]);
    });

    test('restaurar otra copia mientras se bajan los de una: se bajan los de '
        'la última', () async {
      await phone.spend('Café', 5000);
      await phone.spend('Pan', 600);
      await service.run();
      final other = another();
      final theirs = other.drive(drive);
      final i = await other.restorer.inspect(
        await theirs.download(
          driveEmail,
          (await theirs.copies(driveEmail)).single,
        ),
        password: password,
      );
      await other.restore(i);
      final restoring = other.drive(drive);
      await restoring.keepPendingRestore(driveEmail, i.inDrive, i.key!);
      final first = await restoring.downloadPending(
        onProgress: (done, _) {
          if (done == 1) {
            unawaited(
              restoring.keepPendingRestore(driveEmail, i.inDrive, i.key!),
            );
          }
        },
      );
      expect(first, isNull);
      expect(await restoring.pendingRestore(), 2);
      expect(await restoring.downloadPending(), 0);
      expect(await other.files(), {'Café': true, 'Pan': true});
    });

    test('cancelar la descarga olvida la clave y lo pendiente', () async {
      await phone.spend('Café', 5000);
      await service.run();
      final other = another();
      final theirs = other.drive(drive);
      final i = await other.restorer.inspect(
        await theirs.download(
          driveEmail,
          (await theirs.copies(driveEmail)).single,
        ),
        password: password,
      );
      await theirs.keepPendingRestore(driveEmail, i.inDrive, i.key!);
      expect(other.store.values.values.join(), isNot(contains(password)));
      await theirs.cancelPendingRestore();
      expect(other.store.values, isEmpty);
      expect(await theirs.downloadPending(), isNull);
    });
  });

  test('un comprobante cifrado con otra clave no se abre', () async {
    final plain = File(p.join(root.path, 'foto'))..writeAsStringSync('foto');
    final locked = File(p.join(root.path, 'cifrada'));
    final target = File(p.join(root.path, 'abierta'));
    final key = await cipher.deriveKey(password);
    await cipher.encryptFileWithKey(plain, locked, key);
    await expectLater(
      cipher.decryptFileWithKey(locked, target, await cipher.deriveKey('otra')),
      throwsA(isA<DomainException>()),
    );
    expect(target.existsSync(), isFalse);
    await cipher.decryptFileWithKey(locked, target, key);
    expect(target.readAsStringSync(), 'foto');
  });
}

/// Un Drive que se queda subiendo el primer comprobante, como cuando Android
/// cierra la app a la mitad.
final class _StuckOnAttachments extends FakeDriveFiles {
  final reached = Completer<void>();
  bool isStuck = true;

  @override
  Future<void> upload(String? email, File file, String name) async {
    if (isStuck && name.startsWith('hoymoni-comprobante-')) {
      reached.complete();
      await Completer<void>().future;
    }
    return super.upload(email, file, name);
  }
}

/// Un Drive donde caben los datos, pero no los comprobantes.
final class _FullForAttachments extends FakeDriveFiles {
  bool hasSpace = false;

  @override
  Future<void> upload(String? email, File file, String name) {
    if (!hasSpace && name.startsWith('hoymoni-comprobante-')) {
      throw DriveException(DriveProblem.storageFull);
    }
    return super.upload(email, file, name);
  }
}

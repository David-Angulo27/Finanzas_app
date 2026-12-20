import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:archive/archive_io.dart';
import 'package:drift/native.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/backup/backup_cipher.dart';
import 'package:finanzas_app/data/backup/backup_restorer.dart';
import 'package:finanzas_app/data/backup/backup_service.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_attachment_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/backup/backup.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/attachment_fakes.dart';
import '../helpers/full_database.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');

/// Pocas iteraciones: en las pruebas importa el formato, no la lentitud.
const testCipher = BackupCipher(iterations: 1000);

void main() {
  late Directory root;
  late AppPaths paths;
  late AppDatabase db;
  late File dbFile;
  late Directory attachmentsDir;

  AppDatabase openFile(File f) => AppDatabase(NativeDatabase(f));

  BackupService service() => BackupService(
    db,
    paths,
    FixedClock(DateTime(2026, 11, 30, 15, 20, 5)),
    cipher: testCipher,
  );

  Future<File> createBackup(Directory directory, {String? password}) async =>
      (await service().createBackup(directory, password: password)).file;

  BackupRestorer restorer() => BackupRestorer(
    paths,
    currentSchemaVersion: AppDatabase.currentSchemaVersion,
    cipher: testCipher,
    openDatabase: openFile,
  );

  /// Un gasto "Café" con un comprobante.
  Future<String> seed() async {
    await fundCash(db);
    final account = (await DriftAccountRepository(
      db,
    ).watchBalances().first).single.account.id;
    final food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
    final txId = await DriftLedgerRepository(db).record(
      ExpenseDraft(
        date: LocalDate(2026, 11, 26),
        amount: cop(8000),
        accountId: account,
        categoryId: food,
        description: 'Café',
      ),
    );
    await DriftAttachmentRepository(db, () async => attachmentsDir).add(
      txId,
      pickedFile(
        Directory(p.join(root.path, 'elegidos')),
        bytes: List.generate(3000, (i) => i % 251),
      ),
    );
    return txId;
  }

  Future<List<String>> descriptions(AppDatabase database) async => [
    for (final t in await DriftLedgerRepository(
      database,
    ).watchTransactions().first)
      t.description ?? '',
  ];

  setUp(() async {
    root = Directory.systemTemp.createTempSync('finanzas_backup_test');
    dbFile = File(p.join(root.path, 'docs', 'finanzas.sqlite'));
    await dbFile.parent.create(recursive: true);
    attachmentsDir = Directory(p.join(root.path, 'support', 'comprobantes'));
    paths = AppPaths(
      databaseFile: () async => dbFile,
      attachmentsDirectory: () async => attachmentsDir,
      workDirectory: () async =>
          Directory(p.join(root.path, 'support', 'respaldos')),
      exportDirectory: () async => Directory(p.join(root.path, 'cache')),
    );
    db = openFile(dbFile);
  });

  tearDown(() async {
    await closeQuietly(db);
    root.deleteSync(recursive: true);
  });

  test('la copia trae manifiesto, base de datos y comprobantes', () async {
    await seed();
    final out = Directory(p.join(root.path, 'out'));
    final file = await createBackup(out);
    expect(p.basename(file.path), 'hoymoni-copia-20261130-152005.zip');

    final archive = ZipDecoder().decodeBytes(file.readAsBytesSync());
    final names = archive.files.map((f) => f.name).toList();
    expect(names, contains('manifest.json'));
    expect(names, contains('finanzas.sqlite'));
    expect(names.where((n) => n.startsWith('comprobantes/')), hasLength(1));
    final manifest = BackupManifest.fromJson(
      (jsonDecode(
        utf8.decode(archive.findFile('manifest.json')!.content as List<int>),
      ) as Map).cast<String, Object?>(),
    );
    expect(manifest.schemaVersion, AppDatabase.currentSchemaVersion);
    expect(manifest.counts[BackupCounts.transactions], 1);
    expect(manifest.counts[BackupCounts.attachments], 1);
    expect(manifest.attachments.single.size, 3000);
    // No queda la carpeta de trabajo.
    expect(
      Directory(p.join(root.path, 'support', 'respaldos', 'crear'))
          .existsSync(),
      isFalse,
    );
  });

  test(
    'crear, revisar y restaurar devuelve los datos y los comprobantes',
    () async {
      final txId = await seed();
      final backup = await createBackup(Directory(p.join(root.path, 'out')));

      // Cambios después de la copia: se pierden al restaurar.
      final account = (await DriftAccountRepository(
        db,
      ).watchBalances().first).single.account.id;
      final food = (await DriftCategoryRepository(
        db,
      ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
      await DriftLedgerRepository(db).record(
        ExpenseDraft(
          date: LocalDate(2026, 11, 29),
          amount: cop(50000),
          accountId: account,
          categoryId: food,
          description: 'Mercado',
        ),
      );
      for (final f in attachmentsDir.listSync()) {
        f.deleteSync();
      }

      final inspection = await restorer().inspect(backup);
      expect(inspection.source, BackupSource.full);
      expect(inspection.encrypted, isFalse);
      expect(inspection.problems, isEmpty);
      expect(inspection.canRestore, isTrue);
      expect(inspection.createdAt, DateTime(2026, 11, 30, 15, 20, 5));
      expect(inspection.counts[BackupCounts.transactions], 1);

      // La revisión no toca los datos actuales.
      expect(await descriptions(db), containsAll(['Café', 'Mercado']));

      await db.close();
      await restorer().replaceData(inspection);
      db = openFile(dbFile);

      expect(await descriptions(db), ['Café']);
      final attachment = (await DriftAttachmentRepository(
        db,
        () async => attachmentsDir,
      ).watch(txId).first).single;
      final restored = File(p.join(attachmentsDir.path, attachment.fileName));
      expect(restored.readAsBytesSync(), List.generate(3000, (i) => i % 251));
      expect(inspection.staging.existsSync(), isFalse);
      expect(File('${dbFile.path}.anterior').existsSync(), isFalse);
    },
  );

  test('copia cifrada: pide contraseña y rechaza la equivocada', () async {
    await seed();
    final backup = await createBackup(
      Directory(p.join(root.path, 'out')),
      password: 'mi clave segura',
    );
    expect(backup.path, endsWith('.cifrado'));
    final raf = backup.openSync();
    final head = raf.readSync(8);
    raf.closeSync();
    expect(BackupCipher.looksEncrypted(head), isTrue);
    // No hay rastro del contenido en claro.
    expect(
      String.fromCharCodes(backup.readAsBytesSync()).contains('SQLite'),
      isFalse,
    );

    await expectLater(
      restorer().inspect(backup),
      throwsA(isA<BackupPasswordRequired>()),
    );
    await expectLater(
      restorer().inspect(backup, password: 'otra clave'),
      throwsA(isA<DomainException>()),
    );
    final inspection = await restorer().inspect(
      backup,
      password: 'mi clave segura',
    );
    expect(inspection.encrypted, isTrue);
    expect(inspection.canRestore, isTrue);
    expect(inspection.counts[BackupCounts.attachments], 1);
  });

  test('una copia cifrada alterada no se acepta', () async {
    await seed();
    final backup = await createBackup(
      Directory(p.join(root.path, 'out')),
      password: 'mi clave segura',
    );
    final bytes = backup.readAsBytesSync();
    bytes[bytes.length ~/ 2] ^= 0xFF;
    backup.writeAsBytesSync(bytes);
    await expectLater(
      restorer().inspect(backup, password: 'mi clave segura'),
      throwsA(isA<DomainException>()),
    );
  });

  test(
    'base de datos alterada dentro del zip: no se puede restaurar',
    () async {
      await seed();
      final backup = await createBackup(Directory(p.join(root.path, 'out')));
      final archive = ZipDecoder().decodeBytes(backup.readAsBytesSync());
      final tampered = Archive();
      for (final f in archive.files) {
        if (f.name == 'finanzas.sqlite') {
          final data = List<int>.from(f.content as List<int>)..add(0);
          tampered.addFile(ArchiveFile(f.name, data.length, data));
        } else {
          tampered.addFile(f);
        }
      }
      backup.writeAsBytesSync(ZipEncoder().encode(tampered)!);

      final inspection = await restorer().inspect(backup);
      expect(inspection.canRestore, isFalse);
      expect(
        inspection.problems.map((p) => p.message),
        contains('La base de datos de la copia está dañada o fue modificada.'),
      );
      await db.close();
      await expectLater(
        restorer().replaceData(inspection),
        throwsA(isA<DomainException>()),
      );
    },
  );

  test('un comprobante alterado se omite con un aviso', () async {
    await seed();
    final backup = await createBackup(Directory(p.join(root.path, 'out')));
    final archive = ZipDecoder().decodeBytes(backup.readAsBytesSync());
    final tampered = Archive();
    for (final f in archive.files) {
      if (f.name.startsWith('comprobantes/')) {
        tampered.addFile(ArchiveFile(f.name, 3, [1, 2, 3]));
      } else {
        tampered.addFile(f);
      }
    }
    backup.writeAsBytesSync(ZipEncoder().encode(tampered)!);
    // Si el bueno sigue en el teléfono, se conserva y no hay nada que avisar.
    expect((await restorer().inspect(backup)).problems, isEmpty);
    attachmentsDir.deleteSync(recursive: true);

    final inspection = await restorer().inspect(backup);
    expect(inspection.canRestore, isTrue);
    expect(inspection.problems.single.blocking, isFalse);
    expect(
      Directory(p.join(inspection.staging.path, 'comprobantes')).listSync(),
      isEmpty,
    );
  });

  test('un comprobante sin su archivo se avisa al crear la copia', () async {
    await seed();
    final out = Directory(p.join(root.path, 'out'));
    expect((await service().createBackup(out)).missingAttachments, 0);

    for (final f in attachmentsDir.listSync()) {
      f.deleteSync();
    }
    for (final password in [null, 'mi clave segura']) {
      final backup = await service().createBackup(out, password: password);
      expect(backup.missingAttachments, 1);
      // La copia sirve igual: el movimiento está, sin el archivo.
      final inspection = await restorer().inspect(
        backup.file,
        password: password,
      );
      expect(inspection.canRestore, isTrue);
      expect(inspection.counts[BackupCounts.transactions], 1);
    }
  });

  test('rutas peligrosas dentro del zip se ignoran', () async {
    await seed();
    final backup = await createBackup(Directory(p.join(root.path, 'out')));
    final archive = ZipDecoder().decodeBytes(backup.readAsBytesSync())
      ..addFile(ArchiveFile('../../fuera.txt', 4, [1, 2, 3, 4]))
      ..addFile(ArchiveFile('comprobantes/../../fuera2.txt', 1, [1]));
    backup.writeAsBytesSync(ZipEncoder().encode(archive)!);

    final inspection = await restorer().inspect(backup);
    expect(inspection.canRestore, isTrue);
    final work = Directory(p.join(root.path, 'support', 'respaldos'));
    expect(File(p.join(work.path, 'fuera.txt')).existsSync(), isFalse);
    expect(
      File(p.join(root.path, 'support', 'fuera.txt')).existsSync(),
      isFalse,
    );
    expect(File(p.join(work.path, 'fuera2.txt')).existsSync(), isFalse);
  });

  test('la copia .sqlite de las fases anteriores se puede restaurar', () async {
    await seed();
    final legacy = File(p.join(root.path, 'finanzas-respaldo-viejo.sqlite'));
    await db.customStatement('VACUUM INTO ?', [legacy.path]);
    attachmentsDir.deleteSync(recursive: true);

    final inspection = await restorer().inspect(legacy);
    expect(inspection.source, BackupSource.legacy);
    expect(inspection.createdAt, isNull);
    expect(inspection.counts[BackupCounts.transactions], 1);
    // El archivo del comprobante no venía en las copias antiguas.
    expect(inspection.problems.single.blocking, isFalse);
    expect(inspection.canRestore, isTrue);
  });

  test('una base de datos de una versión más nueva se rechaza', () async {
    final newer = File(p.join(root.path, 'nueva.sqlite'));
    final other = openFile(newer);
    await other.customSelect('SELECT 1').get();
    await other.customStatement(
      'PRAGMA user_version = ${AppDatabase.currentSchemaVersion + 1}',
    );
    await other.close();

    final inspection = await restorer().inspect(newer);
    expect(inspection.canRestore, isFalse);
    expect(inspection.problems.single.message, contains('más nueva'));
  });

  test('un archivo cualquiera no es una copia', () async {
    final junk = File(p.join(root.path, 'foto.jpg'))
      ..writeAsBytesSync(List.filled(64, 9));
    await expectLater(
      restorer().inspect(junk),
      throwsA(isA<DomainException>()),
    );
  });

  test('copias automáticas: se guardan las 3 más nuevas', () async {
    await seed();
    final times = [for (var i = 0; i < 5; i++) DateTime(2026, 11, 30, 10, i)];
    for (final t in times) {
      await BackupService(
        db,
        paths,
        FixedClock(t),
        cipher: testCipher,
      ).createSafetyCopy();
    }
    final copies = await service().safetyCopies();
    expect(copies.map((f) => p.basename(f.path)), [
      'hoymoni-copia-20261130-100400.zip',
      'hoymoni-copia-20261130-100300.zip',
      'hoymoni-copia-20261130-100200.zip',
    ]);
  });

  test('si falla el reemplazo, los datos quedan como estaban', () async {
    await seed();
    final backup = await createBackup(Directory(p.join(root.path, 'out')));
    final inspection = await restorer().inspect(backup);
    await db.close();
    // Falla al mover los comprobantes: la carpeta de la copia desaparece y
    // en su lugar queda un archivo con el mismo nombre de destino.
    final staged = Directory(p.join(inspection.staging.path, 'comprobantes'));
    staged.deleteSync(recursive: true);
    File(staged.path).writeAsStringSync('no es una carpeta');
    final before = dbFile.readAsBytesSync();
    final broken = BackupRestorer(
      AppPaths(
        databaseFile: () async => dbFile,
        // Destino imposible: dentro de un archivo.
        attachmentsDirectory: () async =>
            Directory(p.join(dbFile.path, 'comprobantes')),
        workDirectory: paths.workDirectory,
        exportDirectory: paths.exportDirectory,
      ),
      currentSchemaVersion: AppDatabase.currentSchemaVersion,
      openDatabase: openFile,
    );
    await expectLater(broken.replaceData(inspection), throwsA(anything));
    expect(dbFile.readAsBytesSync(), before);
    expect(File('${dbFile.path}.nueva').existsSync(), isFalse);
    db = openFile(dbFile);
    expect(await descriptions(db), ['Café']);
  });

  test('la base de datos copiada se abre con todas las relaciones', () async {
    await seed();
    final backup = await createBackup(Directory(p.join(root.path, 'out')));
    final inspection = await restorer().inspect(backup);
    final copy = openFile(
      File(p.join(inspection.staging.path, 'finanzas.sqlite')),
    );
    addTearDown(copy.close);
    final balance = (await DriftAccountRepository(
      copy,
    ).watchBalances().first).single;
    expect(balance.balance, cop(92000));
    final fk = await copy.customSelect('PRAGMA foreign_key_check').get();
    expect(fk, isEmpty);
    expect(
      (await copy.customSelect('PRAGMA user_version').getSingle())
          .data
          .values
          .single,
      AppDatabase.currentSchemaVersion,
    );
  });

  group('la copia guarda todo', () {
    const photo = 'foto.jpg';
    const pdf = 'factura.pdf';
    final files = {
      photo: List.generate(3000, (i) => i % 251),
      pdf: List.generate(3000, (i) => i % 127),
    };

    Future<void> fill() async {
      await fillEveryTable(db, photo: photo, pdf: pdf);
      await attachmentsDir.create(recursive: true);
      for (final MapEntry(key: name, value: bytes) in files.entries) {
        File(p.join(attachmentsDir.path, name)).writeAsBytesSync(bytes);
      }
    }

    test('hay datos de prueba en todas las tablas y columnas', () async {
      await fill();
      expect(
        await emptySpots(db),
        isEmpty,
        reason:
            'Agrega un dato de prueba en fillEveryTable '
            '(test/helpers/full_database.dart) para que se compruebe que la '
            'copia lo guarda.',
      );
      // Y la copia lo nombra antes de restaurar.
      expect(await service().currentCounts(), {
        BackupCounts.accounts: 6, // Con "Efectivo", que viene con la base.
        BackupCounts.debitCards: 1,
        BackupCounts.cards: 1,
        BackupCounts.loans: 1,
        BackupCounts.transactions: TransactionType.values.length,
        BackupCounts.categories: isPositive,
        BackupCounts.people: 1,
        BackupCounts.debts: 2,
        BackupCounts.budgets: 1,
        BackupCounts.recurring: 1,
        BackupCounts.attachments: 2,
      });
      expect(
        BackupCounts.labels.keys,
        unorderedEquals((await service().currentCounts()).keys),
      );
    });

    for (final password in [null, 'mi clave segura']) {
      test('en un teléfono nuevo queda idéntico, '
          '${password == null ? 'sin' : 'con'} contraseña', () async {
        await fill();
        final before = await dumpDatabase(db);
        final backup = await createBackup(
          Directory(p.join(root.path, 'out')),
          password: password,
        );

        // Otro teléfono: sus propias carpetas y la app recién instalada.
        final phone = Directory(p.join(root.path, 'nuevo'));
        final newDbFile = File(p.join(phone.path, 'docs', 'finanzas.sqlite'));
        await newDbFile.parent.create(recursive: true);
        final newAttachments = Directory(p.join(phone.path, 'comprobantes'));
        final fresh = openFile(newDbFile);
        expect(await dumpDatabase(fresh), isNot(before));
        await fresh.close();
        final newRestorer = BackupRestorer(
          AppPaths(
            databaseFile: () async => newDbFile,
            attachmentsDirectory: () async => newAttachments,
            workDirectory: () async =>
                Directory(p.join(phone.path, 'respaldos')),
            exportDirectory: () async => Directory(p.join(phone.path, 'cache')),
          ),
          currentSchemaVersion: AppDatabase.currentSchemaVersion,
          cipher: testCipher,
          openDatabase: openFile,
        );
        final inspection = await newRestorer.inspect(
          backup,
          password: password,
        );
        expect(inspection.problems, isEmpty);
        await newRestorer.replaceData(inspection);

        final restored = openFile(newDbFile);
        addTearDown(() => closeQuietly(restored));
        final after = await dumpDatabase(restored);
        await closeQuietly(restored);
        expect(after.keys, before.keys);
        for (final table in before.keys) {
          expect(after[table], before[table], reason: table);
        }
        expect({
          for (final f in newAttachments.listSync().whereType<File>())
            p.basename(f.path): f.readAsBytesSync(),
        }, files);
      });
    }
  });

  group('Copias cifradas y restauración segura (D56)', () {
    const password = 'clave-secreta-9F2x';

    Future<File> encryptedBackup() async {
      await seed();
      return createBackup(
        Directory(p.join(root.path, 'out')),
        password: password,
      );
    }

    test('las copias nuevas usan 600 000 iteraciones (mínimo de OWASP)', () {
      expect(BackupCipher.defaultIterations, greaterThanOrEqualTo(600000));
      expect(const BackupCipher().iterations, BackupCipher.defaultIterations);
    });

    test(
      'un archivo cortado se rechaza antes de pedir la contraseña',
      () async {
        final backup = await encryptedBackup();
        final bytes = backup.readAsBytesSync();
        backup.writeAsBytesSync(bytes.sublist(0, 30));
        await expectLater(
          restorer().inspect(backup),
          throwsA(
            isA<DomainException>().having(
              (e) => e.message,
              'message',
              contains('incompleto o dañado'),
            ),
          ),
        );
      },
    );

    test(
      'una copia incompatible se rechaza antes de pedir la contraseña',
      () async {
        final backup = await encryptedBackup();
        final bytes = backup.readAsBytesSync();
        // Iteraciones imposibles en la cabecera (p. ej. un formato futuro o
        // un archivo manipulado para dejar el teléfono pegado).
        bytes.setRange(8, 12, [0xFF, 0xFF, 0xFF, 0xFF]);
        backup.writeAsBytesSync(bytes);
        await expectLater(
          restorer().inspect(backup),
          throwsA(
            isA<DomainException>().having(
              (e) => e.message,
              'message',
              contains('no es compatible'),
            ),
          ),
        );
      },
    );

    test('cada copia guarda sus iteraciones: las anteriores se siguen '
        'abriendo', () async {
      final backup = await encryptedBackup(); // 1000 iteraciones
      final newer = BackupRestorer(
        paths,
        currentSchemaVersion: AppDatabase.currentSchemaVersion,
        cipher: const BackupCipher(iterations: 5000),
        openDatabase: openFile,
      );
      final inspection = await newer.inspect(backup, password: password);
      expect(inspection.canRestore, isTrue);
      await newer.discard(inspection);
    });

    test('contraseña equivocada: no queda nada descifrado y los datos '
        'actuales no cambian', () async {
      final backup = await encryptedBackup();
      final before = await descriptions(db);
      await expectLater(
        restorer().inspect(backup, password: 'no-es-la-clave'),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'message',
            contains('no es correcta'),
          ),
        ),
      );
      expect(await descriptions(db), before);
      final work = await paths.workDirectory();
      final leftovers = work.existsSync()
          ? work
                .listSync(recursive: true)
                .whereType<File>()
                .where((f) => f.path.endsWith('copia.zip'))
          : const <File>[];
      expect(leftovers, isEmpty);
    });

    test(
      'cancelar la restauración descarta lo revisado sin tocar nada',
      () async {
        final backup = await encryptedBackup();
        final before = await descriptions(db);
        final inspection = await restorer().inspect(backup, password: password);
        expect(inspection.staging.existsSync(), isTrue);
        await restorer().discard(inspection);
        expect(inspection.staging.existsSync(), isFalse);
        expect(await descriptions(db), before);
      },
    );

    test('la contraseña nunca aparece en print ni en debugPrint', () async {
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = originalDebugPrint);
      await runZoned(
        () async {
          final backup = await encryptedBackup();
          await expectLater(
            restorer().inspect(backup, password: 'no-es-$password'),
            throwsA(isA<DomainException>()),
          );
          final inspection = await restorer().inspect(
            backup,
            password: password,
          );
          await restorer().discard(inspection);
        },
        zoneSpecification: ZoneSpecification(
          print: (self, parent, zone, line) => logs.add(line),
        ),
      );
      expect(logs.where((l) => l.contains(password)), isEmpty);
      // Tampoco en el archivo: va cifrado y sin la contraseña.
      final out = Directory(p.join(root.path, 'out'));
      for (final f in out.listSync().whereType<File>()) {
        expect(
          String.fromCharCodes(f.readAsBytesSync()),
          isNot(contains(password)),
        );
      }
    });
  });
}

import 'dart:io';

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/attachment_picker.dart';
import 'package:finanzas_app/data/io/thumbnail_store.dart';
import 'package:finanzas_app/data/repositories/attachment_cleaner.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_attachment_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/attachments/attachment.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/attachment_fakes.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

void main() {
  late AppDatabase db;
  late Directory root;
  late Directory dir;
  late Directory picked;
  late DriftLedgerRepository ledger;
  late DriftAttachmentRepository attachments;
  late FakeAttachmentTools tools;
  late ThumbnailStore thumbnails;
  late String bank;
  late String shopping;
  late String txId;

  AttachmentFile photo({int size = 2048, String name = 'factura.jpg'}) =>
      pickedFile(picked, name: name, size: size);
  ExpenseDraft expense(int amount) => ExpenseDraft(
    date: today,
    amount: cop(amount),
    accountId: bank,
    categoryId: shopping,
  );

  setUp(() async {
    db = createTestDatabase();
    root = Directory.systemTemp.createTempSync('comprobantes');
    dir = Directory(p.join(root.path, 'comprobantes'));
    picked = Directory(p.join(root.path, 'cache', 'comprobantes-nuevos'));
    tools = FakeAttachmentTools();
    thumbnails = ThumbnailStore(
      tools,
      () async => Directory(p.join(root.path, 'cache')),
      () async => dir,
    );
    ledger = DriftLedgerRepository(db);
    attachments = DriftAttachmentRepository(
      db,
      () async => dir,
      thumbnails: thumbnails,
    );
    bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Banco',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(100000),
        openingDate: today,
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    shopping = cats.firstWhere((c) => c.name == 'Compras').id;
    txId = await ledger.record(expense(30000));
  });

  tearDown(() async {
    await db.close();
    root.deleteSync(recursive: true);
  });

  List<File> saved() =>
      dir.existsSync() ? dir.listSync().cast<File>() : const [];

  group('Repositorio de comprobantes', () {
    test('guarda el archivo en su carpeta, lo cuenta y quita el '
        'temporal', () async {
      final file = photo();
      await attachments.add(txId, file);
      final a = (await attachments.watch(txId).first).single;
      expect((a.originalName, a.sizeBytes), ('factura.jpg', 2048));
      final path = await attachments.pathOf(a);
      expect(p.dirname(path), dir.path);
      expect(File(path).lengthSync(), 2048);
      expect(File(file.path).existsSync(), isFalse);
      final tx = (await ledger.watchTransactions().first).single;
      expect(tx.attachmentCount, 1);
      // Adjuntar no toca saldos ni el movimiento.
      expect(tx.amount, cop(30000));
    });

    test('quitar borra la fila, el archivo y la miniatura', () async {
      await attachments.add(txId, photo());
      await attachments.add(txId, photo(size: 100));
      final list = await attachments.watch(txId).first;
      final thumb = (await thumbnails.of(list.first))!;
      expect(thumb.existsSync(), isTrue);
      await attachments.delete([for (final a in list) a.id]);
      expect(await attachments.watch(txId).first, isEmpty);
      expect(saved(), isEmpty);
      expect(thumb.existsSync(), isFalse);
      // El movimiento sigue igual.
      expect((await ledger.watchTransactions().first).single.id, txId);
    });

    test('si falla, no deja archivos huérfanos y el elegido sigue '
        'ahí', () async {
      await ledger.delete(txId);
      final file = photo();
      for (final id in [txId, 'no-existe']) {
        await expectLater(
          attachments.add(id, file),
          throwsA(isA<DomainException>()),
        );
      }
      expect(saved(), isEmpty);
      expect(File(file.path).existsSync(), isTrue);
    });

    test('se conservan al eliminar y deshacer el movimiento', () async {
      await attachments.add(txId, photo());
      await ledger.delete(txId);
      await ledger.undoDelete(txId);
      expect(await attachments.watch(txId).first, hasLength(1));
    });

    test('el mismo archivo no se repite en un movimiento, pero sí en '
        'otro', () async {
      await attachments.add(txId, photo());
      await expectLater(
        attachments.add(txId, photo(name: 'otro-nombre.jpg')),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'mensaje',
            '"otro-nombre.jpg" ya está en este movimiento.',
          ),
        ),
      );
      // Mismo peso, otro contenido: sí.
      await attachments.add(
        txId,
        pickedFile(picked, bytes: List.filled(2048, 8)),
      );
      final other = await ledger.record(expense(5000));
      await attachments.add(other, photo());
      expect(await attachments.watch(txId).first, hasLength(2));
      expect(await attachments.watch(other).first, hasLength(1));
      expect(saved(), hasLength(3));
    });

    test('hasta 10 por movimiento', () async {
      for (var i = 1; i <= AttachmentRules.maxPerTransaction; i++) {
        await attachments.add(txId, photo(size: i));
      }
      await expectLater(
        attachments.add(txId, photo(size: 999)),
        throwsA(AttachmentRules.tooMany),
      );
      expect(saved(), hasLength(10));
    });

    test('se guardan junto con el movimiento nuevo, todo o nada', () async {
      final files = [photo(size: 10), photo(size: 20, name: 'b.jpg')];
      final id = await attachments.recordWith(
        files,
        () => ledger.record(expense(1000)),
        movementOf: (id) => id,
      );
      expect(await attachments.watch(id).first, hasLength(2));
      expect(picked.listSync(), isEmpty);

      // Si un archivo falla, tampoco queda el movimiento.
      final before = (await ledger.watchTransactions().first).length;
      final good = photo(size: 30);
      await expectLater(
        attachments.recordWith(
          [good, photo(size: 30)],
          () => ledger.record(expense(2000)),
          movementOf: (id) => id,
        ),
        throwsA(isA<DomainException>()),
      );
      expect((await ledger.watchTransactions().first).length, before);
      expect(saved(), hasLength(2));
      expect(File(good.path).existsSync(), isTrue);

      // Y si el movimiento falla, no queda ningún archivo.
      await expectLater(
        attachments.recordWith(
          [good],
          () => ledger.record(expense(99999999)),
          movementOf: (id) => id,
        ),
        throwsA(isA<DomainException>()),
      );
      expect(saved(), hasLength(2));
    });

    test('todos, con la fecha y el nombre de su movimiento, también los '
        'eliminados', () async {
      await attachments.add(txId, photo());
      final other = await ledger.record(
        ExpenseDraft(
          date: today.addDays(-40),
          amount: cop(10),
          accountId: bank,
          categoryId: shopping,
          description: 'Zapatos',
        ),
      );
      await attachments.add(other, photo());
      await ledger.delete(other);
      final all = await attachments.watchAll().first;
      expect(
        {for (final s in all) s.title: (s.date, s.isDeleted)},
        {'Compras': (today, false), 'Zapatos': (today.addDays(-40), true)},
      );
    });
  });

  group('Miniaturas', () {
    test('se hacen una vez, y otra si el teléfono las borra', () async {
      await attachments.add(txId, photo());
      final a = (await attachments.watch(txId).first).single;
      final [x, y] = await Future.wait([thumbnails.of(a), thumbnails.of(a)]);
      expect(x!.path, y!.path);
      await thumbnails.of(a);
      expect(tools.thumbnails, hasLength(1));
      x.deleteSync();
      expect((await thumbnails.of(a))!.existsSync(), isTrue);
      expect(tools.thumbnails, hasLength(2));
    });

    test('la de un archivo que todavía no llega (se baja de Drive) se hace '
        'cuando llega', () async {
      await attachments.add(txId, photo());
      final a = (await attachments.watch(txId).first).single;
      await thumbnails.remove([a.id]);
      final source = File(p.join(dir.path, a.fileName));
      final bytes = source.readAsBytesSync();
      source.deleteSync();
      expect(await thumbnails.of(a), isNull);

      source.writeAsBytesSync(bytes);
      expect((await thumbnails.of(a))!.existsSync(), isTrue);
      expect(
        (await thumbnails.folder()).listSync().map((f) => p.basename(f.path)),
        ['${a.id}.jpg'],
      );
    });

    test('al restaurar se rehacen todas; un ZIP no tiene', () async {
      await attachments.add(txId, photo());
      await attachments.add(
        txId,
        pickedFile(
          picked,
          name: 'factura.zip',
          mimeType: AttachmentRules.zip,
          size: 9,
        ),
      );
      final list = await attachments.watch(txId).first;
      final folder = (await thumbnails.folder())..createSync(recursive: true);
      File(p.join(folder.path, 'vieja.jpg')).writeAsStringSync('x');
      await thumbnails.rebuild(list);
      expect(folder.listSync().map((f) => p.basename(f.path)), [
        '${list.first.id}.jpg',
      ]);
      expect(await thumbnails.of(list.last), isNull);
    });
  });

  group('Limpieza de archivos sin dueño', () {
    late AttachmentCleaner cleaner;
    setUp(
      () => cleaner = AttachmentCleaner(
        db,
        () async => dir,
        () async => Directory(p.join(root.path, 'cache')),
        thumbnails,
      ),
    );
    File leftover(String folder, String name) =>
        File(p.join(root.path, folder, name))
          ..createSync(recursive: true)
          ..writeAsStringSync('x');

    test('borra los que nadie usa, y solo si llevan un día', () async {
      await attachments.add(txId, photo());
      final mine = saved().single;
      leftover('comprobantes', 'huerfano.jpg');
      final temporary = [
        leftover('cache/camera', 'foto-1.jpg'),
        leftover('cache/comprobantes-nuevos', 'a'),
        leftover('cache/compartir', 'factura.pdf'),
        leftover('cache/miniaturas', 'nadie.jpg'),
      ];
      final unrelated = leftover('cache', 'otra-cosa');

      final now = DateTime.now();
      expect(await cleaner.run(now.add(const Duration(hours: 23))), 0);
      expect(saved(), hasLength(2));

      expect(await cleaner.run(now.add(const Duration(hours: 25))), 1);
      expect(saved().single.path, mine.path);
      expect(temporary.where((f) => f.existsSync()), isEmpty);
      expect(unrelated.existsSync(), isTrue);
    });

    test('conserva los de un movimiento eliminado: se puede '
        'deshacer', () async {
      await attachments.add(txId, photo());
      await ledger.delete(txId);
      expect(await cleaner.run(DateTime.now().add(const Duration(days: 2))), 0);
      expect(saved(), hasLength(1));
    });
  });

  test('de lo elegido se separa lo que no sirve, con su motivo', () {
    final bad = pickedFile(picked, name: 'a.exe', mimeType: 'x/exe');
    final result = SystemAttachmentPicker.sorted(
      [photo(), bad],
      ['"extracto.pdf" pesa 12,4 MB; el máximo por archivo es 10,0 MB.'],
    );
    expect(result.files.single.name, 'factura.jpg');
    expect(result.problem, contains('extracto.pdf'));
    expect(result.problem, contains(AttachmentRules.notAllowed.message));
    expect(File(bad.path).existsSync(), isFalse);
  });
}

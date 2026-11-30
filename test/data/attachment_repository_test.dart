import 'dart:io';

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_attachment_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/attachments/attachment.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

AttachmentFile photo({int size = 2048, String name = 'factura.jpg'}) =>
    AttachmentFile(
      name: name,
      mimeType: AttachmentRules.jpeg,
      bytes: List.filled(size, 7),
    );

void main() {
  group('Reglas de comprobantes (punto 24)', () {
    test('tipos permitidos, tamaño y cantidad', () {
      expect(
        AttachmentRules.validate(photo(), existingCount: 0),
        'factura.jpg',
      );
      for (final (file, count) in [
        (const AttachmentFile(name: 'a.exe', mimeType: 'x/exe', bytes: [1]), 0),
        (photo(size: 0), 0),
        (photo(size: AttachmentRules.maxBytes + 1), 0),
        (photo(), AttachmentRules.maxPerTransaction),
      ]) {
        expect(
          () => AttachmentRules.validate(file, existingCount: count),
          throwsA(isA<DomainException>()),
        );
      }
    });

    test('el nombre no puede salirse de la carpeta', () {
      expect(
        AttachmentRules.validate(
          photo(name: '../../secreto/x.jpg'),
          existingCount: 0,
        ),
        '.._.._secreto_x.jpg',
      );
      expect(
        AttachmentRules.validate(photo(name: '  '), existingCount: 0),
        'Comprobante.jpg',
      );
    });

    test('tamaño legible', () {
      expect(AttachmentRules.sizeLabel(500), '500 B');
      expect(AttachmentRules.sizeLabel(250 * 1024), '250 KB');
      expect(AttachmentRules.sizeLabel(1258291), '1,2 MB');
    });
  });

  group('Repositorio de comprobantes', () {
    late AppDatabase db;
    late Directory dir;
    late DriftLedgerRepository ledger;
    late DriftAttachmentRepository attachments;
    late String txId;

    setUp(() async {
      db = createTestDatabase();
      dir = await Directory.systemTemp.createTemp('comprobantes');
      ledger = DriftLedgerRepository(db);
      attachments = DriftAttachmentRepository(db, () async => dir);
      final bank = await DriftAccountRepository(db).create(
        AccountInput(
          name: 'Banco',
          kind: AccountKind.bank,
          currencyCode: 'COP',
          openingBalance: cop(100000),
          openingDate: today,
        ),
      );
      final cats = await DriftCategoryRepository(db).watchAll().first;
      txId = await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(30000),
          accountId: bank,
          categoryId: cats.firstWhere((c) => c.name == 'Compras').id,
        ),
      );
    });

    tearDown(() async {
      await db.close();
      await dir.delete(recursive: true);
    });

    test(
      'guarda el archivo en su carpeta y lo cuenta en la operación',
      () async {
        await attachments.add(txId, photo());
        final list = await attachments.watch(txId).first;
        expect(list.single.originalName, 'factura.jpg');
        expect(list.single.sizeBytes, 2048);
        final file = File(await attachments.pathOf(list.single));
        expect(file.parent.path, dir.path);
        expect(await file.length(), 2048);
        final tx = (await ledger.watchTransactions().first).single;
        expect(tx.attachmentCount, 1);
        // Adjuntar no toca saldos ni el movimiento.
        expect(tx.amount, cop(30000));
      },
    );

    test('quitar borra la fila y el archivo', () async {
      final id = await attachments.add(txId, photo());
      final a = (await attachments.watch(txId).first).single;
      final path = await attachments.pathOf(a);
      await attachments.delete(id);
      expect(await attachments.watch(txId).first, isEmpty);
      expect(File(path).existsSync(), isFalse);
    });

    test('si falla, no deja archivos huérfanos', () async {
      await ledger.delete(txId);
      await expectLater(
        attachments.add(txId, photo()),
        throwsA(isA<DomainException>()),
      );
      await expectLater(
        attachments.add('no-existe', photo()),
        throwsA(isA<DomainException>()),
      );
      expect(dir.listSync(), isEmpty);
    });

    test('se conservan al eliminar y deshacer el movimiento', () async {
      await attachments.add(txId, photo());
      await ledger.delete(txId);
      await ledger.undoDelete(txId);
      expect(await attachments.watch(txId).first, hasLength(1));
    });
  });
}

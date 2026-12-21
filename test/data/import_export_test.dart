import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:finanzas_app/core/io/csv.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/table_file.dart';
import 'package:finanzas_app/data/io/transaction_export.dart';
import 'package:finanzas_app/data/io/xlsx.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_import_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/import/transaction_import.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

void main() {
  group('CSV', () {
    test('ida y vuelta con separador, comillas, saltos y tildes', () {
      final rows = [
        ['Fecha', 'Descripción', 'Valor'],
        ['26/11/2026', 'Almuerzo; "corrientazo"', '-25.000'],
        ['25/11/2026', 'Línea 1\nLínea 2', '1.000,50'],
      ];
      final text = Csv.encode(rows);
      expect(text.startsWith('﻿'), isTrue);
      expect(Csv.decode(text), rows);
    });

    test('detecta coma o tabulador y lee Latin-1', () {
      expect(Csv.decode('a,b\n1,2\n'), [
        ['a', 'b'],
        ['1', '2'],
      ]);
      expect(Csv.decode('a\tb\r\n1\t2'), [
        ['a', 'b'],
        ['1', '2'],
      ]);
      expect(Csv.decodeBytes(latin1.encode('Descripción;Año\n')), [
        ['Descripción', 'Año'],
      ]);
    });
  });

  group('Excel (.xlsx)', () {
    test('serie de fechas como Excel', () {
      expect(Xlsx.serialOf(today), 46352);
      expect(Xlsx.dateOfSerial(46352), today);
      expect(Xlsx.columnName(0), 'A');
      expect(Xlsx.columnName(26), 'AA');
      expect(Xlsx.columnIndex('AA'), 26);
    });

    test('ida y vuelta: textos, números exactos y fechas reales', () {
      final bytes = Xlsx.encode([
        ['Fecha', 'Descripción', 'Importe'],
        [today, 'Café & <pan> ñ', const XlsxNumber('-25000.5')],
        [null, 'Sin fecha', const XlsxNumber('1234567')],
      ]);
      expect(Xlsx.decode(bytes), [
        ['Fecha', 'Descripción', 'Importe'],
        ['2026-11-26', 'Café & <pan> ñ', '-25000.5'],
        ['', 'Sin fecha', '1234567'],
      ]);
    });

    test('un archivo que no es Excel da un error claro', () {
      expect(
        () => Xlsx.decode(utf8.encode('hola')),
        throwsA(isA<FormatException>()),
      );
      expect(
        () => TableFile.read(PickedFile('viejo.xls', utf8.encode('x'))),
        throwsA(isA<FormatException>()),
      );
    });

    test('un Excel dañado por dentro da el mismo error claro', () {
      List<int> zip(Map<String, String> files) {
        final archive = Archive();
        for (final MapEntry(:key, :value) in files.entries) {
          final bytes = utf8.encode(value);
          archive.addFile(ArchiveFile(key, bytes.length, bytes));
        }
        return ZipEncoder().encode(archive)!;
      }

      final broken = [
        // El libro no describe ninguna hoja.
        zip({
          'xl/workbook.xml': '<workbook><sheets/></workbook>',
          'xl/_rels/workbook.xml.rels': '<Relationships/>',
        }),
        // La hoja no dice cuál es su relación.
        zip({
          'xl/workbook.xml':
              '<workbook><sheets><sheet name="A"/></sheets></workbook>',
          'xl/_rels/workbook.xml.rels': '<Relationships/>',
        }),
        // La hoja está cortada a la mitad.
        zip({'xl/worksheets/sheet1.xml': '<worksheet><sheetData><row>'}),
      ];
      for (final bytes in broken) {
        expect(
          () => Xlsx.decode(bytes),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              'El archivo no es un Excel (.xlsx) válido.',
            ),
          ),
        );
      }
    });

    test('importes exactos sin double', () {
      expect(TransactionExport.decimal(const Money(2500050, 'COP')), '25000.5');
      expect(TransactionExport.decimal(const Money(2500000, 'COP')), '25000');
      expect(TransactionExport.decimal(const Money(-5, 'COP')), '-0.05');
      expect(
        TransactionExport.decimal(const Money(123456, 'COP'), separator: ','),
        '1234,56',
      );
    });
  });

  group('Importar y exportar con la base de datos', () {
    late AppDatabase db;
    late DriftAccountRepository accounts;
    late DriftLedgerRepository ledger;
    late DriftImportRepository imports;
    late String bank;
    late Map<String, Category> categories;

    setUp(() async {
      db = createTestDatabase();
      accounts = DriftAccountRepository(db);
      ledger = DriftLedgerRepository(db);
      imports = DriftImportRepository(db, ledger);
      bank = await accounts.create(
        AccountInput(
          name: 'Bancolombia',
          kind: AccountKind.savings,
          currencyCode: 'COP',
          openingBalance: cop(1000000),
          openingDate: LocalDate(2026, 1, 1),
        ),
      );
      categories = {
        for (final c in await DriftCategoryRepository(db).watchAll().first)
          c.id: c,
      };
    });
    tearDown(() => db.close());

    Future<Money> bankBalance() async => (await accounts.watchBalances().first)
        .firstWhere((b) => b.account.id == bank)
        .balance;

    String categoryId(String name) =>
        categories.values.firstWhere((c) => c.name == name).id;

    ExpenseDraft expense(int amount) => ExpenseDraft(
      date: today,
      amount: cop(amount),
      accountId: bank,
      categoryId: categoryId('Alimentación'),
      description: 'Compra $amount',
    );

    test('importa todo en un lote y deshacer devuelve el saldo', () async {
      final id = await imports.importDrafts('extracto.csv', [
        expense(25000),
        expense(5000),
      ]);
      expect(await bankBalance(), cop(970000));
      final batch = (await imports.watchBatches().first).single;
      expect(batch.id, id);
      expect(batch.rowCount, 2);
      expect(batch.fileName, 'extracto.csv');

      await imports.undo(id);
      expect(await bankBalance(), cop(1000000));
      expect(await ledger.watchTransactions().first, isEmpty);
      expect((await imports.watchBatches().first).single.isUndone, isTrue);
      await expectLater(imports.undo(id), throwsA(isA<DomainException>()));
    });

    test('si una fila falla, no se importa ninguna', () async {
      final bad = ExpenseDraft(
        date: today,
        amount: cop(1000),
        accountId: 'no-existe',
        categoryId: categoryId('Alimentación'),
      );
      await expectLater(
        imports.importDrafts('malo.csv', [expense(25000), bad]),
        throwsA(isA<DomainException>()),
      );
      expect(await bankBalance(), cop(1000000));
      expect(await imports.watchBatches().first, isEmpty);
      expect(await ledger.watchTransactions().first, isEmpty);
    });

    test(
      'lo exportado se vuelve a leer igual (y se marca como duplicado)',
      () async {
        await ledger.record(expense(25000));
        await ledger.record(
          IncomeDraft(
            date: today,
            amount: const Money(10000050, 'COP'),
            accountId: bank,
            categoryId: categoryId('Otros ingresos'),
            description: 'Venta',
          ),
        );
        final existing = await ledger.watchTransactions().first;
        final accountMap = {
          for (final b in await accounts.watchBalances().first)
            b.account.id: b.account,
        };

        for (final format in ExportFormat.values) {
          final bytes = TransactionExport.encode(existing, format);
          final table = TableFile.read(
            PickedFile(TransactionExport.fileName(today, format), bytes),
          );
          expect(table.first, TransactionExport.header);
          final plan = ImportPlan.build(
            table,
            mapping: ImportMapping(
              columns: ImportMapping.guessColumns(table.first),
            ),
            accounts: accountMap,
            categories: categories,
            existing: existing,
          );
          expect(
            plan.errors.map((r) => r.errors),
            isEmpty,
            reason: format.name,
          );
          expect(plan.duplicates, hasLength(2), reason: format.name);
          final income = plan.rows
              .map((r) => r.draft)
              .whereType<IncomeDraft>()
              .single;
          expect(
            income.amount,
            const Money(10000050, 'COP'),
            reason: format.name,
          );
          expect(income.date, today, reason: format.name);
          expect(income.description, 'Venta', reason: format.name);
        }
      },
    );
  });
}

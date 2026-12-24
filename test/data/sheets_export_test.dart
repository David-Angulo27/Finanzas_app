import 'dart:io';

import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/backup/backup_cipher.dart';
import 'package:finanzas_app/data/backup/backup_service.dart';
import 'package:finanzas_app/data/backup/drive_backup_repository.dart';
import 'package:finanzas_app/data/backup/drive_backup_service.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/transaction_export.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/sheets/sheets_client.dart';
import 'package:finanzas_app/data/sheets/sheets_export_repository.dart';
import 'package:finanzas_app/data/sheets/sheets_export_service.dart';
import 'package:finanzas_app/data/sheets/sheets_layout.dart';
import 'package:finanzas_app/domain/backup/drive_backup.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/privacy/privacy_policy.dart';
import 'package:finanzas_app/domain/sheets/sheets_export.dart';
import 'package:finanzas_app/features/permissions/permission_texts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_drive.dart';
import '../helpers/fake_sheets.dart';
import '../helpers/full_database.dart';

/// Solo lo que usa la exportación: la lista de movimientos.
final class _Ledger implements LedgerRepository {
  _Ledger(this.txs);

  List<TransactionView> txs;

  @override
  Stream<List<TransactionView>> watchTransactions() => Stream.value(txs);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

var _seq = 0;

TransactionView tx(
  TransactionType type,
  LocalDate date,
  int amount, {
  String currency = 'COP',
  String? category,
  String? description,
}) {
  final money = Money.major(amount, currency);
  return TransactionView(
    id: 't${_seq++}',
    type: type,
    date: date,
    description: description,
    categoryName: category,
    lines: [
      TransactionLine(
        accountId: 'a',
        accountName: 'Banco',
        amount: type == TransactionType.income ? money : -money,
      ),
    ],
  );
}

/// Todas las peticiones de un tipo (`updateCells`, `addSheet`…).
List<Map<String, Object?>> kind(
  List<Map<String, Object?>> requests,
  String k,
) => [
  for (final r in requests)
    if (r[k] case final Map<String, Object?> body) body,
];

int? sheetOf(Map<String, Object?> body) => switch (body) {
  {'range': {'sheetId': final int id}} => id,
  {'start': {'sheetId': final int id}} => id,
  {'properties': {'sheetId': final int id}} => id,
  {'sheetId': final int id} => id,
  _ => null,
};

/// Las celdas que escribe [requests] en la pestaña [id].
List<Map<String, Object?>> cells(
  List<Map<String, Object?>> requests,
  int id,
) => [
  for (final u in kind(requests, 'updateCells'))
    if (sheetOf(u) == id)
      for (final row
          in (u['rows'] as List? ?? const []).cast<Map<String, Object?>>())
        for (final c in (row['values']! as List).cast<Map<String, Object?>>())
          c,
];

void main() {
  final dec = LocalDate(2026, 12, 5);
  final now = DateTime(2026, 12, 20, 10);

  group('La hoja', () {
    final txs = [
      tx(TransactionType.income, dec, 3000000, category: 'Trabajo'),
      tx(
        TransactionType.expense,
        dec,
        45000,
        category: 'Comida',
        description: '=IMPORTXML("http://ejemplo.com")',
      ),
      tx(TransactionType.expense, dec, 20, currency: 'USD'),
    ];
    const tabs = [
      SheetTab(id: 1, title: 'Movimientos', bandIds: [7], hasFilter: true),
      SheetTab(id: 2, title: 'Resumen'),
      SheetTab(id: 3, title: 'Léeme'),
      SheetTab(id: 9, title: 'Mis gráficos'),
    ];
    final requests = SheetsLayout.requests(tabs: tabs, txs: txs, now: now);

    test('"Movimientos" lleva las columnas del Excel, en el mismo orden', () {
      final header = cells(requests, 1).take(TransactionExport.header.length);
      expect([
        for (final c in header) (c['userEnteredValue']! as Map)['stringValue'],
      ], TransactionExport.header);
    });

    test('los textos nunca se vuelven fórmulas', () {
      final values = [
        for (final c in [...cells(requests, 1), ...cells(requests, 3)])
          if (c['userEnteredValue'] case final Map<String, Object?> v) v,
      ];
      expect(values.where((v) => v.containsKey('formulaValue')), isEmpty);
      expect(
        values,
        contains(equals({'stringValue': '=IMPORTXML("http://ejemplo.com")'})),
      );
    });

    test('fechas como número de fecha y montos con la moneda de cada fila', () {
      final movement = cells(requests, 1).skip(TransactionExport.header.length);
      final amounts = [
        for (final c in movement)
          if (c['userEnteredFormat'] case {
            'numberFormat': {'type': 'CURRENCY', 'pattern': final String p},
          })
            ((c['userEnteredValue']! as Map)['numberValue'], p),
      ];
      // Valor original, 4×1.000 (cero si no se aplicó) y total (D106).
      expect(amounts, [
        (3000000, '"\$"#,##0'),
        (0, '"\$"#,##0'),
        (3000000, '"\$"#,##0'),
        (45000, '"\$"#,##0'),
        (0, '"\$"#,##0'),
        (45000, '"\$"#,##0'),
        (20, '"US\$"#,##0.00'),
        (0, '"US\$"#,##0.00'),
        (20, '"US\$"#,##0.00'),
      ]);
      expect(movement.first['userEnteredValue'], {
        'numberValue': SheetsExportRules.serialDate(dec),
      });
      final dateFormat = kind(requests, 'repeatCell').single;
      expect(sheetOf(dateFormat), 1);
    });

    test('encabezado fijo, filtros, filas alternadas y anchos ajustados', () {
      final grid = kind(
        requests,
        'updateSheetProperties',
      ).firstWhere((r) => sheetOf(r) == 1);
      expect(
        ((grid['properties']! as Map)['gridProperties']!
            as Map)['frozenRowCount'],
        1,
      );
      expect(kind(requests, 'setBasicFilter'), hasLength(1));
      expect(kind(requests, 'addBanding'), hasLength(1));
      expect(kind(requests, 'autoResizeDimensions'), hasLength(1));
    });

    test('ingresos en verde y gastos en rojo, solo como formato', () {
      Map<String, Object?>? color(int row) {
        final c = cells(
          requests,
          1,
        )[(row + 1) * TransactionExport.header.length + 8];
        return ((c['userEnteredFormat']! as Map)['textFormat']!
                as Map)['foregroundColor']
            as Map<String, Object?>?;
      }

      expect(color(0), isNot(color(1)));
      expect(color(1), color(2));
    });

    test('las pestañas propias se limpian y las de la persona no se tocan', () {
      expect(
        kind(
          requests,
          'updateCells',
        ).where((u) => u['fields'] == '*').map(sheetOf),
        unorderedEquals([1, 2, 3]),
      );
      expect(kind(requests, 'deleteBanding').single['bandedRangeId'], 7);
      expect(kind(requests, 'clearBasicFilter').single['sheetId'], 1);
      for (final r in requests) {
        expect(sheetOf(r.values.single! as Map<String, Object?>), isNot(9));
      }
      expect(kind(requests, 'deleteSheet'), isEmpty);
      expect(kind(requests, 'addSheet'), isEmpty);
    });

    test(
      '"Resumen" suma con fórmulas, por mes y categoría, en cada moneda',
      () {
        final formulas = [
          for (final c in cells(requests, 2))
            if ((c['userEnteredValue'] as Map?)?['formulaValue']
                case final String f)
              f,
        ];
        // Diciembre en COP y en USD; Comida, Sin categoría y Trabajo.
        expect(formulas, hasLength((2 + 3) * 3));
        expect(formulas.first, contains('Movimientos!\$J\$2:\$J=\$B'));
        expect(formulas.first, contains('DATE(2026,12,1)'));
        expect(formulas.first, contains('DATE(2027,1,1)'));
        expect(formulas[1], contains('"Gasto compartido"'));
        expect(formulas[1], contains('-(Movimientos!\$B\$2:\$B="Devolución")'));
        // El gasto del mes suma el 4×1.000 (columna N); por categoría no.
        expect(formulas[1], contains('Movimientos!\$N\$2:\$N'));
        expect(formulas[3 * 2 + 1], isNot(contains('\$N\$2')));
        expect(
          formulas.where((f) => f.contains('\$C\$2:\$C=""')),
          hasLength(2),
        );
        final texts = [
          for (final c in cells(requests, 2))
            if ((c['userEnteredValue'] as Map?)?['stringValue']
                case final String t)
              t,
        ];
        expect(texts.where((t) => t == 'Gastos (total pagado)'), hasLength(2));
        expect(texts, isNot(contains('Gastos')));
      },
    );
  });

  test('la política y el aviso nombran cada columna que se envía', () {
    final policy = [
      for (final section in PrivacyPolicy.sections)
        for (final block in section.blocks)
          if (block is PolicyList)
            for (final item in block.items)
              if (item.title == 'Exportación a Google Sheets (opcional)')
                item.text,
    ].single.toLowerCase();
    final notice = PermissionTexts.sheetsExport.parts.first.$2.toLowerCase();
    // Cómo se nombra cada columna del Excel en los textos.
    const words = {
      'Importe': 'monto',
      'ID': 'identificador',
      'Pagado en otra divisa': 'otra divisa',
      'Tarjeta débito': 'tarjeta débito (su nombre y los últimos 4 dígitos)',
    };
    for (final column in TransactionExport.header) {
      final word = (words[column] ?? column).toLowerCase();
      expect(policy, contains(word), reason: column);
      expect(notice, contains(word), reason: column);
    }
    expect(policy, contains('carpeta llamada "hoymoni"'));
    expect(policy, contains('una vez por semana'));
    expect(policy, contains('uso limitado'));
  });

  group('La exportación', () {
    late MemorySecureStore store;
    late SheetsExportRepository repo;
    late FakeDriveAccess access;
    late FakeSheetsFiles files;
    late _Ledger ledger;
    late SheetsExportService service;

    setUp(() {
      store = MemorySecureStore();
      repo = SheetsExportRepository(store);
      access = FakeDriveAccess();
      files = FakeSheetsFiles();
      ledger = _Ledger([
        tx(TransactionType.income, dec, 100),
        tx(TransactionType.expense, dec, 40),
      ]);
      service = SheetsExportService(
        repo,
        access,
        files,
        ledger,
        FixedClock(now),
      );
    });

    Future<SheetsExportState> enable() async {
      final email = await service.authorize();
      expect(await service.enable(email: email), isNull);
      return repo.load();
    }

    test('crea la carpeta y la hoja, y quita la pestaña vacía', () async {
      final state = await enable();
      expect(state.isEnabled, isTrue);
      expect(state.folderId, startsWith('carpeta-'));
      expect(state.lastRows, 2);
      expect(state.lastExportAt, now);
      expect(files.sheets[state.spreadsheetId]!.map((t) => t.title), [
        'Movimientos',
        'Resumen',
        'Léeme',
      ]);
      expect(access.asked, 1);
    });

    test('cada exportación reescribe la misma hoja y respeta las pestañas '
        'propias', () async {
      final state = await enable();
      final id = state.spreadsheetId!;
      files.addOwnTab(id, 'Mis gráficos');
      ledger.txs = [...ledger.txs, tx(TransactionType.expense, dec, 5)];
      expect(await service.run(), isNull);
      expect(files.created, 1);
      expect(files.sheets[id]!.map((t) => t.title), contains('Mis gráficos'));
      expect((await repo.load()).lastRows, 3);
    });

    test('si la persona borró la hoja, lo dice y ofrece una nueva en la misma '
        'carpeta', () async {
      final state = await enable();
      files.deleteSheet(state.spreadsheetId!);
      expect(await service.run(), SheetsProblem.sheetMissing);
      final missing = await repo.load();
      expect(missing.isMissing, isTrue);
      expect(missing.needsAttention, isTrue);

      expect(await service.recreate(), isNull);
      final again = await repo.load();
      expect(again.spreadsheetId, isNot(state.spreadsheetId));
      expect(again.folderId, state.folderId);
      expect(again.isMissing, isFalse);
    });

    test('sin conexión queda anotado y sigue encendida', () async {
      await enable();
      files.problem = SheetsProblem.offline;
      expect(await service.run(), SheetsProblem.offline);
      final state = await repo.load();
      expect(state.isEnabled, isTrue);
      expect(state.failures, 1);
      expect(state.lastProblem, SheetsProblem.offline);
    });

    test('desconectar olvida la hoja, no la borra, y quita el acceso solo si '
        'se pide', () async {
      final state = await enable();
      expect(await service.disconnect(revoke: false), isFalse);
      expect(access.revoked, isEmpty);
      expect((await repo.load()).isEnabled, isFalse);
      expect(files.sheets, contains(state.spreadsheetId));

      await enable();
      expect(await service.disconnect(revoke: true), isTrue);
      expect(access.revoked, [driveEmail]);
    });

    test('apagada no exporta nada', () async {
      expect(await service.run(), isNull);
      expect(files.writes, 0);
    });
  });

  group('Copias en Drive y Google Sheets, separadas', () {
    late Directory root;
    late AppDatabase db;
    late AppPaths paths;
    late MemorySecureStore store;
    late FakeDriveFiles drive;
    late FakeSheetsFiles sheets;
    late DriveBackupService backups;
    late SheetsExportService export;

    setUp(() async {
      root = Directory.systemTemp.createTempSync('sheets_test');
      final file = File(p.join(root.path, 'finanzas.sqlite'));
      paths = AppPaths(
        databaseFile: () async => file,
        attachmentsDirectory: () async =>
            Directory(p.join(root.path, 'comprobantes')),
        workDirectory: () async => Directory(p.join(root.path, 'respaldos')),
        exportDirectory: () async => Directory(p.join(root.path, 'cache')),
      );
      db = AppDatabase(
        DatabaseConnection(
          NativeDatabase(file),
          closeStreamsSynchronously: true,
        ),
      );
      await fillEveryTable(db, photo: 'foto.jpg', pdf: 'recibo.pdf');
      store = MemorySecureStore();
      final clock = FixedClock(now);
      final access = FakeDriveAccess();
      drive = FakeDriveFiles();
      sheets = FakeSheetsFiles();
      backups = DriveBackupService(
        BackupService(
          db,
          paths,
          clock,
          cipher: const BackupCipher(iterations: 1000),
        ),
        DriveBackupRepository(store),
        access,
        drive,
        paths,
        clock,
      );
      export = SheetsExportService(
        SheetsExportRepository(store),
        access,
        sheets,
        _Ledger([tx(TransactionType.expense, dec, 40)]),
        clock,
      );
      final email = await backups.authorize();
      await backups.activate(
        email: email,
        password: 'clave-inventada-87',
        frequency: DriveFrequency.weekly,
        wifiOnly: true,
      );
      await export.enable(email: email);
    });
    tearDown(() async {
      await db.close();
      root.deleteSync(recursive: true);
    });

    test('las dos a la vez terminan bien', () async {
      final results = await Future.wait([backups.run(), export.run()]);
      expect(results, [null, null]);
      expect(
        drive.files.keys.where((c) => !DriveBackupRules.isAttachment(c)),
        hasLength(1),
      );
      expect(sheets.writes, 2);
    });

    test('si fallan las copias, la hoja se actualiza igual', () async {
      drive.problem = DriveProblem.offline;
      expect(await backups.run(), DriveProblem.offline);
      expect(await export.run(), isNull);
      expect((await SheetsExportRepository(store).load()).failures, 0);
    });

    test(
      'si falla la hoja (borrada o sin conexión), las copias siguen',
      () async {
        sheets.deleteSheet(
          (await SheetsExportRepository(store).load()).spreadsheetId!,
        );
        expect(await export.run(), SheetsProblem.sheetMissing);
        expect(await backups.run(), isNull);
        sheets.problem = SheetsProblem.offline;
        expect(await export.run(), SheetsProblem.offline);
        expect(await backups.run(), isNull);
        final state = await DriveBackupRepository(store).load();
        expect(state.failures, 0);
        expect(state.lastProblem, isNull);
      },
    );

    test('apagar las copias no quita el acceso que usa la hoja', () async {
      expect(
        await backups.deactivate(deleteCopies: false, revoke: false),
        isTrue,
      );
      expect(await export.run(), isNull);
    });
  });
}

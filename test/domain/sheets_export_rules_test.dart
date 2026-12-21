import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/backup/drive_backup.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/sheets/sheets_export.dart';
import 'package:flutter_test/flutter_test.dart';

var _seq = 0;

TransactionView tx(
  TransactionType type,
  LocalDate date,
  int amount, {
  String currency = 'COP',
  String? category,
}) {
  final money = Money.major(amount, currency);
  final lines = switch (type) {
    TransactionType.income || TransactionType.refund => [
      TransactionLine(accountId: 'a', accountName: 'Banco', amount: money),
    ],
    TransactionType.transfer || TransactionType.cardPayment => [
      TransactionLine(accountId: 'a', accountName: 'Banco', amount: -money),
      TransactionLine(accountId: 'b', accountName: 'Otra', amount: money),
    ],
    _ => [
      TransactionLine(accountId: 'a', accountName: 'Banco', amount: -money),
    ],
  };
  return TransactionView(
    id: 't${_seq++}',
    type: type,
    date: date,
    categoryId: category,
    categoryName: category,
    lines: lines,
  );
}

void main() {
  final dec = LocalDate(2026, 12, 5);
  final nov = LocalDate(2026, 11, 20);

  group('Formatos', () {
    test(
      'las fechas van como en Excel y Sheets: días desde el 30-dic-1899',
      () {
        expect(SheetsExportRules.serialDate(LocalDate(1900, 1, 1)), 2);
        expect(SheetsExportRules.serialDate(LocalDate(2026, 1, 1)), 46023);
        expect(SheetsExportRules.serialDate(LocalDate(2026, 12, 20)), 46376);
      },
    );

    test('el formato de moneda usa su símbolo y los decimales de la app', () {
      expect(
        SheetsExportRules.currencyPattern(Currencies.byCode('COP')),
        '"\$"#,##0',
      );
      expect(
        SheetsExportRules.currencyPattern(Currencies.byCode('USD')),
        '"US\$"#,##0.00',
      );
    });

    test('Léeme avisa que se sobrescriben y que las propias se conservan', () {
      final text = SheetsExportRules.readme(DateTime(2026, 12, 20, 9, 5));
      expect(text.join(' '), contains('se borran y se vuelven a escribir'));
      expect(text.join(' '), contains('crea una pestaña nueva'));
      expect(text.last, 'Última exportación: 20 de diciembre de 2026, 09:05.');
    });
  });

  group('Resumen', () {
    test('ingresos, gastos y devoluciones; transferencias y pagos de tarjeta '
        'no cuentan', () {
      final txs = [
        tx(TransactionType.income, dec, 3000000),
        tx(TransactionType.expense, dec, 100000, category: 'Comida'),
        tx(TransactionType.cardFee, dec, 20000),
        tx(TransactionType.refund, dec, 30000, category: 'Comida'),
        tx(TransactionType.transfer, dec, 500000),
        tx(TransactionType.cardPayment, dec, 400000),
      ];
      final t = SheetsExportRules.totals(txs, currency: 'COP');
      expect(t.income, Money.major(3000000, 'COP'));
      expect(t.expense, Money.major(90000, 'COP'));
    });

    test('nunca suma monedas distintas: cada mes va en su moneda', () {
      final txs = [
        tx(TransactionType.expense, dec, 50000),
        tx(TransactionType.expense, dec, 20, currency: 'USD'),
        tx(TransactionType.income, nov, 1000000),
        tx(TransactionType.transfer, LocalDate(2026, 10, 1), 1000),
      ];
      expect(SheetsExportRules.months(txs), [
        (year: 2026, month: 12, currency: 'COP'),
        (year: 2026, month: 12, currency: 'USD'),
        (year: 2026, month: 11, currency: 'COP'),
      ]);
      expect(
        SheetsExportRules.totals(txs, currency: 'USD').expense,
        Money.major(20, 'USD'),
      );
    });

    test('categorías por nombre, y "Sin categoría" para las vacías', () {
      final txs = [
        tx(TransactionType.expense, dec, 1, category: 'transporte'),
        tx(TransactionType.expense, dec, 1, category: 'Comida'),
        tx(TransactionType.expense, dec, 1),
        tx(TransactionType.transfer, dec, 1, category: 'No cuenta'),
      ];
      expect(SheetsExportRules.categories(txs).map((c) => c.label), [
        'Comida',
        'Sin categoría',
        'transporte',
      ]);
    });

    test('nombres de mes en español', () {
      expect(SheetsExportRules.monthLabel(2027, 1), 'Enero 2027');
      expect(SheetsExportRules.monthLabel(2026, 12), 'Diciembre 2026');
    });
  });

  group('Cada semana, el mismo día que las copias', () {
    final now = DateTime(2026, 12, 20, 10);

    test('con copias semanales, el día de la próxima copia', () {
      final delay = SheetsExportRules.firstDelay(
        backups: DriveBackupState(
          isEnabled: true,
          lastSuccessAt: now.subtract(const Duration(days: 2)),
        ),
        sheets: const SheetsExportState(isEnabled: true),
        now: now,
      );
      expect(delay, const Duration(days: 5));
    });

    test('si las copias se acaban de programar, cuenta desde ahora', () {
      for (final f in DriveFrequency.values) {
        final delay = SheetsExportRules.firstDelay(
          backups: DriveBackupState(isEnabled: true, frequency: f),
          sheets: const SheetsExportState(isEnabled: true),
          now: now,
          backupsJustScheduled: true,
        );
        expect(delay, Duration(days: f.days));
      }
    });

    test('sin copias, una semana después de la última exportación', () {
      final delay = SheetsExportRules.firstDelay(
        backups: const DriveBackupState(),
        sheets: SheetsExportState(
          isEnabled: true,
          lastExportAt: now.subtract(const Duration(days: 3)),
        ),
        now: now,
      );
      expect(delay, const Duration(days: 4));
    });

    test('nunca menos de una hora', () {
      final delay = SheetsExportRules.firstDelay(
        backups: DriveBackupState(
          isEnabled: true,
          lastSuccessAt: now.subtract(const Duration(days: 7)),
        ),
        sheets: const SheetsExportState(isEnabled: true),
        now: now,
      );
      expect(delay, const Duration(days: 7));
      final soon = SheetsExportRules.firstDelay(
        backups: DriveBackupState(
          isEnabled: true,
          lastSuccessAt: now.subtract(const Duration(days: 7, minutes: -5)),
        ),
        sheets: const SheetsExportState(isEnabled: true),
        now: now,
      );
      expect(soon, const Duration(hours: 1));
    });

    test('atrasada: pasó más de una semana y un día', () {
      SheetsExportState at(int days) => SheetsExportState(
        isEnabled: true,
        lastExportAt: now.subtract(Duration(days: days)),
      );
      expect(SheetsExportRules.isOverdue(at(7), now), isFalse);
      expect(SheetsExportRules.isOverdue(at(9), now), isTrue);
      final off = SheetsExportState(
        isEnabled: true,
        weekly: false,
        lastExportAt: now.subtract(const Duration(days: 30)),
      );
      expect(SheetsExportRules.isOverdue(off, now), isFalse);
    });
  });

  group('Estado', () {
    test('el enlace es el de la hoja que creó la app', () {
      const state = SheetsExportState(isEnabled: true, spreadsheetId: 'abc');
      expect(
        state.url.toString(),
        'https://docs.google.com/spreadsheets/d/abc/edit',
      );
    });

    test('una hoja borrada pide a la persona enseguida', () {
      const state = SheetsExportState(
        isEnabled: true,
        failures: 1,
        lastProblem: SheetsProblem.sheetMissing,
      );
      expect(state.isMissing, isTrue);
      expect(state.needsAttention, isTrue);
      const offline = SheetsExportState(
        isEnabled: true,
        failures: 2,
        lastProblem: SheetsProblem.offline,
      );
      expect(offline.needsAttention, isFalse);
    });

    test('el único permiso es drive.file', () {
      expect(
        SheetsExportRules.scope,
        'https://www.googleapis.com/auth/drive.file',
      );
    });
  });
}

import 'dart:ui' show Color;

import '../../app/theme/palette.dart';
import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/sheets/sheets_export.dart';
import '../io/transaction_export.dart';
import 'sheets_client.dart';

/// Lo que se le pide a la API de Sheets para dejar la hoja como debe quedar
/// (D87): "Movimientos" con las columnas del Excel y su formato, "Resumen"
/// con fórmulas y "Léeme". Las pestañas de la persona no se tocan.
///
/// Los textos se escriben siempre como texto (`stringValue`): una descripción
/// o un mensaje del banco que empiece con "=" no se vuelve fórmula. Las únicas
/// fórmulas son las del resumen, y las arma la app.
abstract final class SheetsLayout {
  static const _columns = 15;

  // Columnas de "Movimientos" que usa el resumen (ver TransactionExport).
  static const _date = 'A';
  static const _type = 'B';
  static const _category = 'C';
  static const _amount = 'I';
  static const _currency = 'J';
  static const _gmf = 'N';

  static const _header = AppPalette.leaf;
  static const _headerText = AppPalette.white;
  static const _band = AppPalette.mist;
  static const _plain = AppPalette.paper;
  static const _income = AppPalette.income;
  static const _expense = AppPalette.errorLight;
  static const _ink = AppPalette.ink;
  static const _soft = AppPalette.inkSoft;

  /// [replaceOthers]: la hoja recién creada trae una pestaña vacía que sobra.
  static List<Map<String, Object?>> requests({
    required List<SheetTab> tabs,
    required List<TransactionView> txs,
    required DateTime now,
    bool replaceOthers = false,
  }) {
    final requests = <Map<String, Object?>>[];
    final byTitle = {for (final t in tabs) t.title: t};
    var nextId = tabs.fold(0, (m, t) => t.id > m ? t.id : m) + 1;
    final ids = <String, int>{};
    for (final (index, title) in SheetsExportRules.ownTabs.indexed) {
      final found = byTitle[title];
      if (found == null) {
        final id = nextId++;
        ids[title] = id;
        requests.add({
          'addSheet': {
            'properties': {'sheetId': id, 'title': title, 'index': index},
          },
        });
      } else {
        ids[title] = found.id;
        requests.addAll(_clear(found));
      }
    }
    if (replaceOthers) {
      for (final t in tabs) {
        if (!SheetsExportRules.ownTabs.contains(t.title)) {
          requests.add({
            'deleteSheet': {'sheetId': t.id},
          });
        }
      }
    }
    requests
      ..addAll(_movements(ids[SheetsExportRules.movementsTab]!, txs))
      ..addAll(_summary(ids[SheetsExportRules.summaryTab]!, txs))
      ..addAll(_readme(ids[SheetsExportRules.readmeTab]!, now));
    return requests;
  }

  /// Deja la pestaña en blanco: sin datos, formatos, colores ni filtros.
  static List<Map<String, Object?>> _clear(SheetTab tab) => [
    for (final band in tab.bandIds)
      {
        'deleteBanding': {'bandedRangeId': band},
      },
    if (tab.hasFilter)
      {
        'clearBasicFilter': {'sheetId': tab.id},
      },
    {
      'unmergeCells': {
        'range': {'sheetId': tab.id},
      },
    },
    {
      'updateCells': {
        'range': {'sheetId': tab.id},
        'fields': '*',
      },
    },
  ];

  // -------------------------------------------------------- Movimientos

  static List<Map<String, Object?>> _movements(
    int id,
    List<TransactionView> txs,
  ) {
    final table = TransactionExport.rows(txs);
    final rows = table.length;
    return [
      _grid(id, rows: rows + 1, columns: _columns, frozen: 1),
      {
        'updateCells': {
          'start': {'sheetId': id, 'rowIndex': 0, 'columnIndex': 0},
          'rows': [
            {
              'values': [
                for (final title in table.first)
                  {
                    'userEnteredValue': {'stringValue': '$title'},
                    'userEnteredFormat': {
                      'textFormat': {
                        'bold': true,
                        'foregroundColor': _rgb(_headerText),
                      },
                    },
                  },
              ],
            },
            for (final (i, row) in table.skip(1).indexed)
              {'values': _movementRow(txs[i], row)},
          ],
          'fields': 'userEnteredValue,userEnteredFormat',
        },
      },
      if (rows > 1)
        _format(
          _range(id, fromRow: 1, toRow: rows, fromColumn: 0, toColumn: 1),
          {
            'numberFormat': {'type': 'DATE', 'pattern': 'dd/mm/yyyy'},
          },
        ),
      {
        'addBanding': {
          'bandedRange': {
            'range': _range(
              id,
              fromRow: 0,
              toRow: rows,
              fromColumn: 0,
              toColumn: _columns,
            ),
            'rowProperties': {
              'headerColor': _rgb(_header),
              'firstBandColor': _rgb(_plain),
              'secondBandColor': _rgb(_band),
            },
          },
        },
      },
      {
        'setBasicFilter': {
          'filter': {
            'range': _range(
              id,
              fromRow: 0,
              toRow: rows,
              fromColumn: 0,
              toColumn: _columns,
            ),
          },
        },
      },
      {
        'autoResizeDimensions': {
          'dimensions': {
            'sheetId': id,
            'dimension': 'COLUMNS',
            'startIndex': 0,
            'endIndex': _columns,
          },
        },
      },
    ];
  }

  static List<Map<String, Object?>> _movementRow(
    TransactionView t,
    List<Object?> row,
  ) {
    final color = switch (t.type) {
      _ when SheetsExportRules.incomeTypes.contains(t.type) => _income,
      _ when SheetsExportRules.expenseTypes.contains(t.type) => _expense,
      _ => null,
    };
    return [
      for (final (column, cell) in row.indexed)
        {
          ...switch (cell) {
            LocalDate() => {
              'userEnteredValue': {
                'numberValue': SheetsExportRules.serialDate(cell),
              },
            },
            Money() => {
              'userEnteredValue': {'numberValue': number(cell)},
              'userEnteredFormat': {
                'numberFormat': {
                  'type': 'CURRENCY',
                  'pattern': SheetsExportRules.currencyPattern(cell.currency),
                },
                if (color != null)
                  'textFormat': {'foregroundColor': _rgb(color)},
              },
            },
            null || '' => const <String, Object?>{},
            _ => {
              'userEnteredValue': {'stringValue': '$cell'},
              if (color != null && column == 1)
                'userEnteredFormat': {
                  'textFormat': {'foregroundColor': _rgb(color)},
                },
            },
          },
        },
    ];
  }

  /// El importe como número de la hoja. La API solo recibe números JSON: se
  /// pasa por el texto exacto (`25000.5`), sin hacer cuentas con él.
  static num number(Money m) => num.parse(TransactionExport.decimal(m));

  // ------------------------------------------------------------ Resumen

  static List<Map<String, Object?>> _summary(
    int id,
    List<TransactionView> txs,
  ) {
    final months = SheetsExportRules.months(txs);
    final categories = SheetsExportRules.categories(txs);
    final rows = <List<Map<String, Object?>>>[];

    rows
      ..add([_text('Resumen', size: 14, bold: true, color: _header)])
      ..add([
        _text(
          'Se calcula con fórmulas a partir de "${SheetsExportRules.movementsTab}", '
          'en cada moneda por separado. Los gastos son el total pagado: en un '
          'gasto compartido no es solo tu parte, y las cuotas de préstamo no '
          'cuentan, ni sus intereses. Hoymoni lo vuelve a escribir en cada '
          'exportación.',
          color: _soft,
          wrap: true,
        ),
      ])
      ..add([]);

    void table(
      String title,
      String first,
      List<List<Map<String, Object?>>> body,
    ) {
      rows
        ..add([_text(title, size: 12, bold: true, color: _header)])
        ..add([
          for (final h in [
            first,
            'Moneda',
            'Ingresos',
            'Gastos (total pagado)',
            'Balance',
          ])
            _text(h, bold: true, color: _headerText, background: _header),
        ]);
      if (body.isEmpty) {
        rows.add([_text('Todavía no hay ingresos ni gastos.', color: _soft)]);
      } else {
        rows.addAll(body);
      }
      rows.add([]);
    }

    // La fila de la hoja (desde 1) del primer dato de la tabla que sigue: su
    // título y su encabezado van antes.
    final monthStart = rows.length + 3;
    table('Por mes', 'Mes', [
      for (final (i, m) in months.indexed)
        _summaryRow(
          monthStart + i,
          SheetsExportRules.monthLabel(m.year, m.month),
          m.currency,
          _monthFilter(m),
          withGmf: true,
        ),
    ]);
    final categoryStart = rows.length + 3;
    table('Por categoría', 'Categoría', [
      for (final (i, c) in categories.indexed)
        _summaryRow(
          categoryStart + i,
          c.label,
          c.currency,
          _categoryFilter(categoryStart + i, c.label),
        ),
    ]);

    return [
      _grid(id, rows: rows.length + 1, columns: 5, frozen: 0),
      {
        'updateCells': {
          'start': {'sheetId': id, 'rowIndex': 0, 'columnIndex': 0},
          'rows': [
            for (final r in rows) {'values': r},
          ],
          'fields': 'userEnteredValue,userEnteredFormat',
        },
      },
      ..._widths(id, const [240, 90, 150, 150, 150]),
      // La nota ocupa el ancho de las tablas, en varias líneas: en el
      // teléfono no se corta.
      {
        'mergeCells': {
          'range': _range(id, fromRow: 1, toRow: 2, fromColumn: 0, toColumn: 5),
          'mergeType': 'MERGE_ALL',
        },
      },
      {
        'updateDimensionProperties': {
          'range': {
            'sheetId': id,
            'dimension': 'ROWS',
            'startIndex': 1,
            'endIndex': 2,
          },
          'properties': {'pixelSize': 84},
          'fields': 'pixelSize',
        },
      },
    ];
  }

  /// Una fila del resumen en la fila [row] de la hoja (desde 1). [filter]:
  /// la condición del mes o de la categoría.
  ///
  /// El cuatro por mil (D106) suma al gasto del mes, como en Informes; por
  /// categoría no, porque no es de ninguna.
  static List<Map<String, Object?>> _summaryRow(
    int row,
    String label,
    String currency,
    String filter, {
    bool withGmf = false,
  }) {
    final pattern = SheetsExportRules.currencyPattern(
      Currencies.byCode(currency),
    );
    final money = {'type': 'CURRENCY', 'pattern': pattern};
    const m = SheetsExportRules.movementsTab;
    String col(String c) => '$m!\$$c\$2:\$$c';
    String isType(TransactionType t) => '(${col(_type)}="${t.label}")';
    final inCurrency = '(${col(_currency)}=\$B$row)';
    final income = SheetsExportRules.incomeTypes.map(isType).join('+');
    final expense = [...SheetsExportRules.expenseTypes.map(isType)].join('+');
    final refund = isType(SheetsExportRules.refundType);
    return [
      {
        'userEnteredValue': {'stringValue': label},
      },
      {
        'userEnteredValue': {'stringValue': currency},
      },
      {
        'userEnteredValue': {
          'formulaValue':
              '=SUMPRODUCT(($income)*$inCurrency*$filter*${col(_amount)})',
        },
        'userEnteredFormat': {
          'numberFormat': money,
          'textFormat': {'foregroundColor': _rgb(_income)},
        },
      },
      {
        'userEnteredValue': {
          'formulaValue':
              '=SUMPRODUCT(($expense-$refund)*$inCurrency*$filter*'
              '${col(_amount)})'
              '${withGmf ? '+SUMPRODUCT($inCurrency*$filter*${col(_gmf)})' : ''}',
        },
        'userEnteredFormat': {
          'numberFormat': money,
          'textFormat': {'foregroundColor': _rgb(_expense)},
        },
      },
      {
        'userEnteredValue': {'formulaValue': '=C$row-D$row'},
        'userEnteredFormat': {
          'numberFormat': money,
          'textFormat': {'bold': true, 'foregroundColor': _rgb(_ink)},
        },
      },
    ];
  }

  static String _monthFilter(SummaryMonth m) {
    final next = m.month == 12 ? (m.year + 1, 1) : (m.year, m.month + 1);
    const date = '${SheetsExportRules.movementsTab}!\$$_date\$2:\$$_date';
    return '($date>=DATE(${m.year},${m.month},1))*'
        '($date<DATE(${next.$1},${next.$2},1))';
  }

  static String _categoryFilter(int row, String label) {
    const category =
        '${SheetsExportRules.movementsTab}!\$$_category\$2:\$$_category';
    return label == SheetsExportRules.noCategory
        ? '($category="")'
        : '($category=\$A$row)';
  }

  // ------------------------------------------------------------- Léeme

  static List<Map<String, Object?>> _readme(int id, DateTime now) {
    final lines = SheetsExportRules.readme(now);
    return [
      _grid(id, rows: lines.length + 1, columns: 1, frozen: 0),
      {
        'updateCells': {
          'start': {'sheetId': id, 'rowIndex': 0, 'columnIndex': 0},
          'rows': [
            for (final (i, line) in lines.indexed)
              {
                'values': [
                  _text(
                    line,
                    size: i == 0 ? 14 : null,
                    bold: i == 0,
                    color: i == 0 ? _header : _ink,
                    wrap: true,
                  ),
                ],
              },
          ],
          'fields': 'userEnteredValue,userEnteredFormat',
        },
      },
      ..._widths(id, const [720]),
    ];
  }

  // ------------------------------------------------------------ Ayudas

  static Map<String, Object?> _text(
    String text, {
    bool bold = false,
    int? size,
    Color? color,
    Color? background,
    bool wrap = false,
  }) => {
    'userEnteredValue': {'stringValue': text},
    'userEnteredFormat': {
      'textFormat': {
        'bold': bold,
        'fontSize': ?size,
        if (color != null) 'foregroundColor': _rgb(color),
      },
      if (background != null) 'backgroundColor': _rgb(background),
      if (wrap) ...{'wrapStrategy': 'WRAP', 'verticalAlignment': 'TOP'},
    },
  };

  static Map<String, Object?> _grid(
    int id, {
    required int rows,
    required int columns,
    required int frozen,
  }) => {
    'updateSheetProperties': {
      'properties': {
        'sheetId': id,
        'gridProperties': {
          'rowCount': rows,
          'columnCount': columns,
          'frozenRowCount': frozen,
        },
      },
      'fields':
          'gridProperties.rowCount,gridProperties.columnCount,'
          'gridProperties.frozenRowCount',
    },
  };

  static Map<String, Object?> _range(
    int id, {
    required int fromRow,
    required int toRow,
    required int fromColumn,
    required int toColumn,
  }) => {
    'sheetId': id,
    'startRowIndex': fromRow,
    'endRowIndex': toRow,
    'startColumnIndex': fromColumn,
    'endColumnIndex': toColumn,
  };

  static Map<String, Object?> _format(
    Map<String, Object?> range,
    Map<String, Object?> format,
  ) => {
    'repeatCell': {
      'range': range,
      'cell': {'userEnteredFormat': format},
      'fields': 'userEnteredFormat(${format.keys.join(',')})',
    },
  };

  static List<Map<String, Object?>> _widths(int id, List<int> pixels) => [
    for (final (i, size) in pixels.indexed)
      {
        'updateDimensionProperties': {
          'range': {
            'sheetId': id,
            'dimension': 'COLUMNS',
            'startIndex': i,
            'endIndex': i + 1,
          },
          'properties': {'pixelSize': size},
          'fields': 'pixelSize',
        },
      },
  ];

  static Map<String, double> _rgb(Color c) => {
    'red': c.r,
    'green': c.g,
    'blue': c.b,
  };
}

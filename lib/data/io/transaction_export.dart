import 'dart:convert';

import '../../core/date_labels.dart';
import '../../core/io/csv.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/ledger/gmf.dart';
import '../../domain/ledger/transaction.dart';
import 'xlsx.dart';

enum ExportFormat {
  xlsx(
    'Excel (.xlsx)',
    'xlsx',
    'application/vnd.openxmlformats-'
        'officedocument.spreadsheetml.sheet',
  ),
  csv('CSV (.csv)', 'csv', 'text/csv');

  const ExportFormat(this.label, this.extension, this.mimeType);

  final String label;
  final String extension;
  final String mimeType;
}

/// Exportación PARA EL USUARIO: una tabla limpia que se abre en Excel.
///
/// Incluye lo necesario para volver a importarla sin perder información
/// (tipo, cuentas por nombre, moneda e id del movimiento). No reemplaza la
/// copia de seguridad completa (Ajustes → Copia de seguridad), que conserva
/// todas las relaciones internas (cuotas, pagos, recurrentes…).
abstract final class TransactionExport {
  static const header = [
    'Fecha',
    'Tipo',
    'Categoría',
    'Descripción',
    'Cuenta',
    'Destino',
    'Tarjeta débito',
    'Cuotas',
    'Valor original',
    'Moneda',
    'ID',
    'Pagado en otra divisa',
    'Tasa de cambio',
    Gmf.label,
    'Total',
  ];

  /// Columnas del valor original, el cuatro por mil y el total (D106).
  static const amountColumn = 8;
  static const gmfColumn = 13;
  static const totalColumn = 14;

  /// El tipo de un aporte a ahorros confirmado (D101).
  static const savingsLabel = 'Aporte a ahorros';

  /// Una fila por movimiento: textos, fechas e importes como [Money].
  static List<List<Object?>> rows(List<TransactionView> txs) => [
    header,
    for (final t in txs)
      [
        t.date,
        if (t.isSavings) savingsLabel else t.type.label,
        t.categoryName ?? '',
        t.description ?? '',
        t.mainLine.accountName,
        switch (t.type) {
          TransactionType.transfer ||
          TransactionType.cardPayment ||
          TransactionType.cashAdvance ||
          TransactionType.bankLoanPayment => t.destination?.accountName ?? '',
          _ => '',
        },
        t.debitCardLabel ?? '',
        t.installmentCount?.toString() ?? '',
        t.amount,
        t.currencyCode,
        t.id,
        switch (t.original) {
          null => '',
          final m => '${decimal(m, separator: ',')} ${m.currencyCode}',
        },
        t.exchange?.rate.label ?? '',
        // Cero si no se aplicó: así la columna siempre suma.
        t.gmf ?? Money.zero(t.currencyCode),
        t.total,
      ],
  ];

  static List<int> encode(List<TransactionView> txs, ExportFormat format) {
    final table = rows(txs);
    return switch (format) {
      ExportFormat.xlsx => Xlsx.encode([
        for (final row in table)
          [
            for (final cell in row)
              switch (cell) {
                Money() => XlsxNumber(decimal(cell)),
                _ => cell,
              },
          ],
      ], sheet: 'Movimientos'),
      ExportFormat.csv => utf8.encode(
        Csv.encode([
          for (final row in table)
            [
              for (final cell in row)
                switch (cell) {
                  // Excel en español: coma decimal y fecha día/mes/año.
                  Money() => decimal(cell, separator: ','),
                  LocalDate() => DateLabels.numeric(cell),
                  _ => '${cell ?? ''}',
                },
            ],
        ]),
      ),
    };
  }

  /// Importe exacto en unidades de la moneda, sin pasar por `double`:
  /// 2500050 centavos COP → "25000.5"; 2500000 → "25000".
  static String decimal(Money m, {String separator = '.'}) {
    final units = m.currency.minorUnits;
    final negative = m.minor < 0;
    final digits = m.minor.abs().toString().padLeft(units + 1, '0');
    final whole = digits.substring(0, digits.length - units);
    var fraction = units == 0 ? '' : digits.substring(digits.length - units);
    fraction = fraction.replaceAll(RegExp(r'0+$'), '');
    final text = fraction.isEmpty ? whole : '$whole$separator$fraction';
    return negative ? '-$text' : text;
  }

  /// "movimientos_2026-11-26.xlsx".
  static String fileName(LocalDate today, ExportFormat format) =>
      'movimientos_${today.toIso()}.${format.extension}';
}

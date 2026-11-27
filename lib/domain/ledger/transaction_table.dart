import 'transaction.dart';
import 'transaction_filter.dart';

/// Columnas de la vista tipo hoja de cálculo.
enum TableColumn {
  date('Fecha'),
  type('Tipo'),
  category('Categoría'),
  description('Descripción'),
  account('Cuenta'),
  card('Tarjeta'),
  amount('Importe');

  const TableColumn(this.label);

  final String label;
}

/// Qué se muestra en "Cuenta" y "Tarjeta" para un movimiento.
///
/// Como en el ejemplo del documento de requisitos: una compra con tarjeta de
/// crédito no tiene cuenta (—) y su tarjeta es la de crédito; un pago con
/// débito tiene cuenta (el banco) y tarjeta (la débito).
extension TransactionTableCells on TransactionView {
  /// Cuenta de dinero disponible que participa (o la de origen en
  /// transferencias). `null` si el movimiento es solo de una tarjeta.
  String? get accountCell {
    final main = mainLine;
    if (isCreditCardLine(main)) return null;
    if (type == TransactionType.transfer) {
      return '${main.accountName} → ${destination?.accountName ?? '?'}';
    }
    return main.accountName;
  }

  /// Tarjeta de crédito (compra, cargo, pago) o débito con la que se pagó.
  String? get cardCell {
    if (type == TransactionType.cardPayment) {
      final card = destination?.accountName;
      return debitCardLabel == null ? card : '$card (con $debitCardLabel)';
    }
    if (isCreditCardLine(mainLine)) {
      final n = installmentCount;
      return n == null
          ? mainLine.accountName
          : '${mainLine.accountName} · $n cuotas';
    }
    return debitCardLabel;
  }

  bool isCreditCardLine(TransactionLine line) => line.isCreditCard;

  /// Valor de una columna como texto, para buscar u ordenar.
  String textOf(TableColumn column) => switch (column) {
    TableColumn.date => date.toIso(),
    TableColumn.type => type.label,
    TableColumn.category => categoryName ?? '',
    TableColumn.description => description ?? '',
    TableColumn.account => accountCell ?? '',
    TableColumn.card => cardCell ?? '',
    TableColumn.amount => '${amount.minor}',
  };
}

/// Orden de la tabla. Por defecto, los más recientes primero (como el
/// historial).
final class TableSort {
  const TableSort(this.column, {this.ascending = false});

  final TableColumn column;
  final bool ascending;

  static const byDateDesc = TableSort(TableColumn.date);

  /// Tocar el encabezado activo invierte el orden; otro lo activa (las
  /// fechas e importes empiezan de mayor a menor, el texto de A a Z).
  TableSort toggle(TableColumn tapped) => tapped == column
      ? TableSort(column, ascending: !ascending)
      : TableSort(
          tapped,
          ascending: tapped != TableColumn.date && tapped != TableColumn.amount,
        );

  /// Ordena una copia de [txs]. Es estable: a igual valor se conserva el
  /// orden original (el más reciente primero).
  List<TransactionView> apply(List<TransactionView> txs) {
    if (column == TableColumn.date && !ascending) return txs;
    final indexed = [for (final (i, t) in txs.indexed) (i, t)];
    int compare((int, TransactionView) a, (int, TransactionView) b) {
      final c = _compareValues(a.$2, b.$2);
      final directed = ascending ? c : -c;
      return directed != 0 ? directed : a.$1.compareTo(b.$1);
    }

    indexed.sort(compare);
    return [for (final (_, t) in indexed) t];
  }

  int _compareValues(TransactionView a, TransactionView b) => switch (column) {
    TableColumn.date => a.date.compareTo(b.date),
    // Importes de monedas distintas no se comparan entre sí: se agrupan por
    // moneda y dentro de cada una se ordena por valor.
    TableColumn.amount =>
      a.currencyCode != b.currencyCode
          ? a.currencyCode.compareTo(b.currencyCode)
          : a.amount.minor.compareTo(b.amount.minor),
    _ => TransactionFilter.normalize(
      a.textOf(column),
    ).compareTo(TransactionFilter.normalize(b.textOf(column))),
  };
}

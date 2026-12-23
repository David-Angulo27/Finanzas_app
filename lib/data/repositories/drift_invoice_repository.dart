import 'package:drift/drift.dart';

import '../../domain/invoices/dian_invoice.dart';
import '../../domain/invoices/invoice_repository.dart';
import '../database/app_database.dart';
import '../database/converters.dart';

final class DriftInvoiceRepository implements InvoiceRepository {
  DriftInvoiceRepository(this._db);

  final AppDatabase _db;

  @override
  Future<String> recordWith(
    DianInvoice invoice,
    Future<String> Function() record,
  ) => _db.transaction(() async {
    final id = await record();
    await _db
        .into(_db.invoiceTable)
        .insertOnConflictUpdate(
          InvoiceTableCompanion.insert(
            transactionId: id,
            cufe: Value(invoice.cufe),
            nit: Value(invoice.nit),
            number: Value(_short(invoice.number, 40)),
          ),
        );
    return id;
  });

  @override
  Future<InvoiceMatch?> findByCufe(String cufe) async {
    final row = await _db
        .customSelect(
          'SELECT t.id, t.date FROM invoices i '
          'JOIN transactions t ON t.id = i.transaction_id '
          'WHERE i.cufe = ? AND t.deleted_at IS NULL '
          'ORDER BY t.date DESC LIMIT 1',
          variables: [Variable.withString(cufe.toLowerCase())],
          readsFrom: {_db.invoiceTable, _db.transactionTable},
        )
        .getSingleOrNull();
    if (row == null) return null;
    return (
      transactionId: row.read<String>('id'),
      date: const LocalDateConverter().fromSql(row.read<String>('date')),
    );
  }

  static String? _short(String? text, int max) =>
      text == null || text.length <= max ? text : text.substring(0, max);
}

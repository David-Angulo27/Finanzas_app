import '../../core/local_date.dart';
import '../ledger/transaction.dart';
import 'dian_invoice.dart';

/// Un movimiento que ya tiene una factura.
typedef InvoiceMatch = ({String transactionId, LocalDate date});

/// Las facturas electrónicas de los movimientos (D102).
abstract interface class InvoiceRepository {
  /// Hace [record], que registra un movimiento y devuelve su id, y le guarda
  /// [invoice]: todo o nada.
  Future<String> recordWith(
    DianInvoice invoice,
    Future<String> Function() record,
  );

  /// El movimiento vigente (no eliminado) que ya tiene ese CUFE, si hay.
  Future<InvoiceMatch?> findByCufe(String cufe);
}

/// Lo que se recuerda de un comercio por su NIT (D102), con las reglas de
/// comercios de la captura.
abstract final class InvoiceRules {
  static const _nitPrefix = 'nit:';

  /// La clave de la regla de un NIT.
  static String ruleKey(String nit) => '$_nitPrefix$nit';

  /// Si la regla es de un NIT (y no del nombre de un comercio en un SMS).
  static bool isNitKey(String merchantKey) =>
      merchantKey.startsWith(_nitPrefix);

  /// El NIT de una regla de NIT.
  static String? nitOf(String merchantKey) =>
      isNitKey(merchantKey) ? merchantKey.substring(_nitPrefix.length) : null;

  /// La descripción que se sugiere: el nombre recordado o `Factura <número>`.
  static String descriptionFor(DianInvoice invoice, {String? rememberedName}) {
    if (rememberedName case final name? when name.trim().isNotEmpty) {
      return name.trim();
    }
    if (invoice.number case final n?) return 'Factura $n';
    return 'Factura electrónica';
  }

  /// El nombre que se recuerda del NIT tras guardar: lo que quedó en la
  /// descripción, si la persona lo escribió (no el `Factura …` sugerido).
  static String? nameToRemember(DianInvoice invoice, String description) {
    final name = description.trim();
    if (name.isEmpty || name == descriptionFor(invoice)) return null;
    return name.length > 60 ? name.substring(0, 60).trim() : name;
  }

  /// De un recibo sin QR (D103): el nombre que la persona dejó escrito.
  static String? receiptNameToRemember(String description) {
    final name = description.trim();
    if (name.isEmpty) return null;
    return name.length > 60 ? name.substring(0, 60).trim() : name;
  }

  /// Solo los gastos guardan factura.
  static bool accepts(TransactionDraft draft) => draft is ExpenseDraft;
}

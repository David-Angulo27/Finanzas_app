import 'package:drift/drift.dart';

import '../../../domain/accounts/account.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/ledger/transaction.dart';
import '../converters.dart';
import 'common.dart';
import 'currencies_table.dart';
import 'planning_tables.dart';

/// Cuentas: efectivo, bancos, billeteras… (y, en fases siguientes, tarjetas
/// y deudas con personas). El saldo actual NO se guarda: se deriva.
@DataClassName('AccountRow')
class AccountTable extends Table with AuditColumns {
  @override
  String get tableName => 'accounts';

  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get kind => textEnum<AccountKind>()();
  TextColumn get currencyCode => text().references(CurrencyTable, #code)();
  IntColumn get openingBalance => integer().withDefault(const Constant(0))();
  TextColumn get openingDate => text().map(const LocalDateConverter())();
  TextColumn get institution => text().withLength(max: 60).nullable()();

  /// Últimos 4 dígitos (v10), para reconocerla en un SMS. Nunca el número
  /// completo.
  TextColumn get lastDigits => text().nullable().customConstraint(
    'NULL CHECK (last_digits IS NULL OR '
    "last_digits GLOB '[0-9][0-9][0-9][0-9]')",
  )();

  /// Llave Bre-B (v16, D96): para recibir dinero. No es una clave ni permite
  /// sacar nada. El tipo y el valor van juntos o ninguno.
  TextColumn get paymentKeyType => text().nullable()();
  TextColumn get paymentKey => text().withLength(max: 101).nullable()();

  /// Cómo se ve (v9, D63): claves del catálogo y de la paleta, nunca logos.
  TextColumn get institutionId => text().nullable()();
  TextColumn get initials => text().nullable()();
  TextColumn get colorToken => text().nullable()();
  TextColumn get networkId => text().nullable()();
  BoolColumn get institutionManual =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get colorManual => boolean().withDefault(const Constant(false))();
  DateTimeColumn get archivedAt => dateTime().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Tarjeta débito (v5): medio de pago de una cuenta bancaria o billetera.
/// No tiene saldo propio. Solo se guardan los últimos 4 dígitos, nunca el
/// número completo. RESTRICT: una cuenta con tarjetas no se borra.
@DataClassName('DebitCardRow')
class DebitCardTable extends Table with AuditColumns {
  @override
  String get tableName => 'debit_cards';

  TextColumn get id => text()();
  TextColumn get accountId =>
      text().references(AccountTable, #id, onDelete: KeyAction.restrict)();
  TextColumn get name => text().withLength(min: 1, max: 40)();
  TextColumn get lastDigits => text().nullable()();
  DateTimeColumn get archivedAt => dateTime().nullable()();

  /// Desde cuándo se maneja aparte, con su bolsillo (v21, D104). Se guarda
  /// con la hora de SQLite, como `created_at`, para compararlas. Nula: todo
  /// unificado con la cuenta.
  DateTimeColumn get separateSince => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK (last_digits IS NULL OR (length(last_digits) = 4 AND '
        "last_digits GLOB '[0-9][0-9][0-9][0-9]'))",
  ];
}

/// Paso de dinero entre una cuenta y el bolsillo de su tarjeta débito (v21,
/// D104): positivo, a la tarjeta; negativo, de vuelta a la cuenta. NO es un
/// movimiento: no cambia saldos ni informes, solo reparte el saldo de la
/// cuenta (`CardPocketRules`). RESTRICT: una tarjeta con bolsillo se archiva.
@DataClassName('CardPocketMoveRow')
class CardPocketMoveTable extends Table with AuditColumns {
  @override
  String get tableName => 'card_pocket_moves';

  TextColumn get id => text()();
  TextColumn get debitCardId =>
      text().references(DebitCardTable, #id, onDelete: KeyAction.restrict)();
  IntColumn get amount => integer()();
  TextColumn get currencyCode => text().references(CurrencyTable, #code)();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (amount <> 0)'];
}

/// Lote de importación (v6): agrupa los movimientos que entraron desde un
/// archivo, para poder deshacer la importación completa.
@DataClassName('ImportBatchRow')
class ImportBatchTable extends Table with AuditColumns {
  @override
  String get tableName => 'import_batches';

  TextColumn get id => text()();
  TextColumn get fileName => text().withLength(max: 200)();
  IntColumn get rowCount => integer()();

  /// Cuándo se deshizo (sus movimientos quedaron eliminados).
  DateTimeColumn get undoneAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DataClassName('CategoryRow')
class CategoryTable extends Table with AuditColumns {
  @override
  String get tableName => 'categories';

  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 40)();
  TextColumn get kind => textEnum<CategoryKind>()();
  TextColumn get emoji => text().withLength(min: 1, max: 16)();
  DateTimeColumn get archivedAt => dateTime().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {kind, name},
  ];
}

/// Operación (cabecera). Sus efectos sobre cuentas están en [EntryTable].
@DataClassName('TransactionRow')
@TableIndex(name: 'idx_transactions_date', columns: {#date})
@TableIndex(name: 'idx_transactions_refund_of', columns: {#refundOfId})
class TransactionTable extends Table with AuditColumns, SoftDeleteColumn {
  @override
  String get tableName => 'transactions';

  TextColumn get id => text()();
  TextColumn get type => textEnum<TransactionType>()();
  TextColumn get date => text().map(const LocalDateConverter())();
  TextColumn get description => text().withLength(max: 200).nullable()();

  /// Obligatoria en ingresos y gastos; nula en transferencias. RESTRICT: una
  /// categoría usada no se puede borrar (se desactiva).
  TextColumn get categoryId => text().nullable().references(
    CategoryTable,
    #id,
    onDelete: KeyAction.restrict,
  )();

  /// Tarjeta débito con la que se pagó (v5). RESTRICT: una tarjeta usada se
  /// archiva, no se borra.
  TextColumn get debitCardId => text().nullable().references(
    DebitCardTable,
    #id,
    onDelete: KeyAction.restrict,
  )();

  /// Lote de importación del que vino (v6).
  TextColumn get importBatchId => text().nullable().references(
    ImportBatchTable,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Regla recurrente que generó esta operación (v4). Si la regla se borra,
  /// el movimiento se conserva.
  TextColumn get recurringRuleId => text().nullable().references(
    RecurringRuleTable,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// En una devolución (v7): el gasto original. RESTRICT: un gasto con
  /// devoluciones no se borra físicamente.
  TextColumn get refundOfId => text().nullable().references(
    TransactionTable,
    #id,
    onDelete: KeyAction.restrict,
  )();

  /// En la comisión de un avance (v18, D100): el avance. Se elimina y se
  /// restaura con él. RESTRICT: un avance con comisión no se borra
  /// físicamente.
  TextColumn get feeOfId => text().nullable().references(
    TransactionTable,
    #id,
    onDelete: KeyAction.restrict,
  )();

  /// Si intervino otra moneda (v11, D67): el importe en ella y la tasa, en
  /// millonésimas (ver `ExchangeRate`). Las tres van juntas o son nulas.
  IntColumn get originalAmount => integer().nullable()();
  TextColumn get originalCurrency => text().nullable()();
  IntColumn get exchangeRate => integer().nullable()();

  /// El cuatro por mil (v22, D106), en la moneda del movimiento (siempre
  /// COP). Ya está sumado en las partidas: el valor original es lo que movió
  /// la cuenta sin él. Nulo = no se aplicó (los movimientos de antes).
  IntColumn get gmfAmount => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Conciliación (v7): saldo de la app frente al saldo real en una fecha. Si
/// no coincidían, [adjustmentId] es el ajuste que registró la diferencia.
@DataClassName('ReconciliationRow')
@TableIndex(name: 'idx_reconciliations_account', columns: {#accountId})
class ReconciliationTable extends Table with AuditColumns {
  @override
  String get tableName => 'reconciliations';

  TextColumn get id => text()();
  TextColumn get accountId =>
      text().references(AccountTable, #id, onDelete: KeyAction.restrict)();
  TextColumn get date => text().map(const LocalDateConverter())();

  /// Saldos con el signo de la cuenta (en tarjetas, negativo = deuda).
  IntColumn get appBalance => integer()();
  IntColumn get realBalance => integer()();
  TextColumn get currencyCode => text().references(CurrencyTable, #code)();
  TextColumn get adjustmentId => text().nullable().references(
    TransactionTable,
    #id,
    onDelete: KeyAction.setNull,
  )();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Partida: importe con signo sobre una cuenta. Fuente de verdad de saldos.
@DataClassName('EntryRow')
@TableIndex(name: 'idx_entries_account', columns: {#accountId})
@TableIndex(name: 'idx_entries_transaction', columns: {#transactionId})
class EntryTable extends Table {
  @override
  String get tableName => 'entries';

  TextColumn get id => text()();
  TextColumn get transactionId =>
      text().references(TransactionTable, #id, onDelete: KeyAction.cascade)();

  /// RESTRICT: una cuenta con partidas no se puede borrar (se archiva).
  TextColumn get accountId =>
      text().references(AccountTable, #id, onDelete: KeyAction.restrict)();

  /// Unidad mínima de la moneda, con signo. Nunca cero.
  IntColumn get amount => integer()();
  TextColumn get currencyCode => text().references(CurrencyTable, #code)();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (amount <> 0)'];
}

/// La factura electrónica de un movimiento (v20, D102): lo que dijo su QR.
/// Se borra con el movimiento; si el movimiento se elimina (borrado lógico),
/// queda, y se restaura con él.
@DataClassName('InvoiceRow')
@TableIndex(name: 'idx_invoices_cufe', columns: {#cufe})
class InvoiceTable extends Table with AuditColumns {
  @override
  String get tableName => 'invoices';

  TextColumn get transactionId =>
      text().references(TransactionTable, #id, onDelete: KeyAction.cascade)();

  /// CUFE o CUDE, en minúsculas.
  TextColumn get cufe => text().withLength(max: 96).nullable()();

  /// NIT del comercio, solo dígitos.
  TextColumn get nit => text().withLength(max: 12).nullable()();

  /// Número de la factura.
  TextColumn get number => text().withLength(max: 40).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {transactionId};
}

/// Comprobante adjunto a una operación (v7): foto, factura o recibo. El
/// archivo (comprimido) vive en la carpeta privada de la app; aquí solo su
/// nombre. Si la operación se elimina definitivamente, se borra con ella.
@DataClassName('AttachmentRow')
@TableIndex(name: 'idx_attachments_transaction', columns: {#transactionId})
class AttachmentTable extends Table {
  @override
  String get tableName => 'attachments';

  TextColumn get id => text()();
  TextColumn get transactionId =>
      text().references(TransactionTable, #id, onDelete: KeyAction.cascade)();

  /// Nombre del archivo dentro de la carpeta de comprobantes.
  TextColumn get fileName => text().unique()();

  /// Nombre original (solo para mostrar).
  TextColumn get originalName => text().withLength(min: 1, max: 200)();
  TextColumn get mimeType => text()();
  IntColumn get sizeBytes => integer()();
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (size_bytes > 0)'];
}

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

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK (last_digits IS NULL OR (length(last_digits) = 4 AND '
        "last_digits GLOB '[0-9][0-9][0-9][0-9]'))",
  ];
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

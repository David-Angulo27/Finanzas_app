import 'package:drift/drift.dart';

import '../converters.dart';
import 'common.dart';
import 'ledger_tables.dart';

/// Persona con la que hay deudas o gastos compartidos (v7). Se archiva, no
/// se borra, si tiene historial.
@DataClassName('PersonRow')
class PersonTable extends Table with AuditColumns {
  @override
  String get tableName => 'people';

  TextColumn get id => text()();
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get note => text().withLength(max: 200).nullable()();
  DateTimeColumn get archivedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Datos propios de una deuda con una persona (v7). La deuda es una cuenta
/// `personReceivable` ("me deben") o `personPayable` ("debo"); lo pendiente
/// NO se guarda: es el saldo derivado de esa cuenta, como en las tarjetas.
@DataClassName('DebtDetailsRow')
@TableIndex(name: 'idx_debt_details_person', columns: {#personId})
class DebtDetailsTable extends Table with AuditColumns {
  @override
  String get tableName => 'debt_details';

  TextColumn get accountId =>
      text().references(AccountTable, #id, onDelete: KeyAction.cascade)();
  TextColumn get personId =>
      text().references(PersonTable, #id, onDelete: KeyAction.restrict)();
  TextColumn get dueDate => text().map(const LocalDateConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {accountId};
}

/// Parte de un gasto compartido (v7). [personId] nulo = mi parte. Si la
/// parte genera una deuda (me debe, o le debo a quien pagó), [debtAccountId]
/// es esa cuenta interna: su estado (pendiente/pagada) se deriva de ella.
@DataClassName('SharedExpensePartRow')
@TableIndex(name: 'idx_shared_parts_transaction', columns: {#transactionId})
class SharedExpensePartTable extends Table {
  @override
  String get tableName => 'shared_expense_parts';

  TextColumn get id => text()();
  TextColumn get transactionId =>
      text().references(TransactionTable, #id, onDelete: KeyAction.cascade)();
  TextColumn get personId => text().nullable().references(
    PersonTable,
    #id,
    onDelete: KeyAction.restrict,
  )();
  IntColumn get share => integer()();
  TextColumn get debtAccountId => text().nullable().references(
    AccountTable,
    #id,
    onDelete: KeyAction.restrict,
  )();
  BoolColumn get isPayer => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (share >= 0)'];
}

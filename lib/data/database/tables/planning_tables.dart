import 'package:drift/drift.dart';

import '../../../domain/ledger/transaction.dart';
import '../../../domain/recurring/recurring.dart';
import '../converters.dart';
import 'common.dart';
import 'currencies_table.dart';
import 'ledger_tables.dart';

/// Presupuesto mensual por categoría. Lo gastado NO se guarda: se deriva.
@DataClassName('BudgetRow')
class BudgetTable extends Table with AuditColumns {
  @override
  String get tableName => 'budgets';

  TextColumn get id => text()();

  /// CASCADE: solo se puede borrar una categoría sin movimientos; en ese
  /// caso su presupuesto ya no tiene sentido.
  TextColumn get categoryId =>
      text().references(CategoryTable, #id, onDelete: KeyAction.cascade)();
  IntColumn get limitAmount => integer()();
  TextColumn get currencyCode => text().references(CurrencyTable, #code)();
  IntColumn get alertPercent => integer().withDefault(const Constant(80))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {categoryId, currencyCode},
  ];

  @override
  List<String> get customConstraints => [
    'CHECK (limit_amount > 0)',
    'CHECK (alert_percent BETWEEN 1 AND 100)',
  ];
}

/// Regla de un movimiento que se repite. [nextDate] es la próxima ocurrencia
/// sin registrar ni omitir; avanza en la misma transacción que registra la
/// operación, así nunca se duplica.
@DataClassName('RecurringRuleRow')
class RecurringRuleTable extends Table with AuditColumns {
  @override
  String get tableName => 'recurring_rules';

  TextColumn get id => text()();
  TextColumn get type => textEnum<TransactionType>()();
  IntColumn get amount => integer()();
  TextColumn get currencyCode => text().references(CurrencyTable, #code)();

  /// RESTRICT: una cuenta o categoría usada por una regla no se borra.
  TextColumn get accountId =>
      text().references(AccountTable, #id, onDelete: KeyAction.restrict)();
  TextColumn get toAccountId => text().nullable().references(
    AccountTable,
    #id,
    onDelete: KeyAction.restrict,
  )();
  TextColumn get categoryId => text().nullable().references(
    CategoryTable,
    #id,
    onDelete: KeyAction.restrict,
  )();
  TextColumn get description => text().withLength(max: 200).nullable()();
  TextColumn get frequency => textEnum<RecurrenceFrequency>()();
  TextColumn get startDate => text().map(const LocalDateConverter())();
  TextColumn get endDate => text().map(const LocalDateConverter()).nullable()();
  TextColumn get nextDate => text().map(const LocalDateConverter())();
  BoolColumn get isAutomatic => boolean().withDefault(const Constant(false))();
  DateTimeColumn get pausedAt => dateTime().nullable()();

  /// Esencial o flexible (D61). Las reglas anteriores a v8 quedan como
  /// esenciales.
  TextColumn get priority =>
      textEnum<RecurringPriority>().withDefault(const Constant('essential'))();

  /// Si se cobra en otra moneda (v11, D67), como en `TransactionTable`.
  IntColumn get originalAmount => integer().nullable()();
  TextColumn get originalCurrency => text().nullable()();
  IntColumn get exchangeRate => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (amount > 0)'];
}

/// Avisos únicos ya enviados (p. ej. "llevas el 80 % del presupuesto de
/// noviembre"), para no repetirlos.
@DataClassName('NotificationLogRow')
class NotificationLogTable extends Table {
  @override
  String get tableName => 'notification_log';

  TextColumn get key => text()();
  DateTimeColumn get sentAt => dateTime().withDefault(currentDateAndTime)();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

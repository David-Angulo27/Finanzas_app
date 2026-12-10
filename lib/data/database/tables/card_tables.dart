import 'package:drift/drift.dart';

import '../../../domain/cards/card.dart';
import '../../../domain/cards/installment_terms.dart';
import '../../../domain/recurring/recurring.dart';
import '../converters.dart';
import 'common.dart';
import 'ledger_tables.dart';

/// Datos propios de una tarjeta de crédito. La deuda NO se guarda: es el
/// saldo (derivado) de su cuenta. Nunca se guarda el número de la tarjeta.
@DataClassName('CardDetailsRow')
class CardDetailsTable extends Table with AuditColumns {
  @override
  String get tableName => 'card_details';

  TextColumn get accountId =>
      text().references(AccountTable, #id, onDelete: KeyAction.cascade)();
  IntColumn get creditLimit => integer()();
  IntColumn get statementDay => integer()();
  IntColumn get dueDay => integer()();

  /// Cuota de manejo (las tres columnas son nulas si no tiene).
  IntColumn get feeAmount => integer().nullable()();
  TextColumn get feeFrequency => textEnum<FeeFrequency>().nullable()();
  TextColumn get feeNextDate =>
      text().map(const LocalDateConverter()).nullable()();

  @override
  Set<Column<Object>> get primaryKey => {accountId};

  @override
  List<String> get customConstraints => [
    'CHECK (credit_limit >= 0)',
    'CHECK (statement_day BETWEEN 1 AND 31)',
    'CHECK (due_day BETWEEN 1 AND 31)',
    'CHECK ((fee_amount IS NULL) = (fee_frequency IS NULL) '
        'AND (fee_amount IS NULL) = (fee_next_date IS NULL))',
    'CHECK (fee_amount IS NULL OR fee_amount > 0)',
  ];
}

/// Compra diferida a cuotas. El gasto completo es la operación
/// [transactionId]; el plan solo reparte su capital en el tiempo.
@DataClassName('InstallmentPlanRow')
class InstallmentPlanTable extends Table with AuditColumns {
  @override
  String get tableName => 'installment_plans';

  TextColumn get id => text()();

  /// Compra que generó el plan; nulo en un plan anterior a la app (v7, D24).
  TextColumn get transactionId => text().nullable().unique().references(
    TransactionTable,
    #id,
    onDelete: KeyAction.cascade,
  )();
  TextColumn get cardId =>
      text().references(AccountTable, #id, onDelete: KeyAction.restrict)();

  /// Solo planes anteriores a la app (v7): lo que en los demás sale de la
  /// compra.
  TextColumn get description => text().nullable()();
  TextColumn get purchaseDate =>
      text().map(const LocalDateConverter()).nullable()();

  /// Cuotas pagadas antes de usar la app (v7).
  IntColumn get priorPaidCount => integer().withDefault(const Constant(0))();

  /// Intereses (v11, D67): partes por millón; nula = tasa cero.
  IntColumn get interestRate => integer().nullable()();
  TextColumn get interestBasis => textEnum<InterestBasis>().nullable()();

  /// Primera cuota que paga intereses.
  IntColumn get interestFrom => integer().withDefault(const Constant(1))();

  /// Nota que explica cómo funcionan los intereses.
  TextColumn get note => text().nullable()();

  /// Esencial o flexible, como un recurrente (v12, D68).
  TextColumn get priority =>
      textEnum<RecurringPriority>().withDefault(const Constant('essential'))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Cuota de una compra: solo capital. Los intereses son cargos aparte.
///
/// "Pagada" se deriva: pagada a mano ([paidManuallyOn]) o cubierta por un
/// pago de tarjeta ([paidByTransactionId]) que no esté eliminado.
@DataClassName('InstallmentRow')
@TableIndex(name: 'idx_installments_paid_by', columns: {#paidByTransactionId})
class InstallmentTable extends Table {
  @override
  String get tableName => 'installments';

  TextColumn get id => text()();
  TextColumn get planId => text().references(
    InstallmentPlanTable,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get number => integer()();
  TextColumn get dueDate => text().map(const LocalDateConverter())();
  IntColumn get principal => integer()();
  TextColumn get paidByTransactionId => text().nullable().references(
    TransactionTable,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get paidManuallyOn =>
      text().map(const LocalDateConverter()).nullable()();

  /// Cargo con el que se registraron sus intereses (v11): para no
  /// proponerlos dos veces.
  TextColumn get interestTransactionId => text().nullable().references(
    TransactionTable,
    #id,
    onDelete: KeyAction.setNull,
  )();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {planId, number},
  ];

  @override
  List<String> get customConstraints => ['CHECK (principal > 0)'];
}

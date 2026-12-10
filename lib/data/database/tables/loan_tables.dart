import 'package:drift/drift.dart';

import '../../../domain/cards/installment_terms.dart';
import '../../../domain/loans/loan.dart';
import '../../../domain/recurring/recurring.dart';
import '../converters.dart';
import 'common.dart';
import 'ledger_tables.dart';

/// Condiciones de un préstamo del banco (v13, D68). Lo que se debe NO se
/// guarda: es el saldo (derivado) de su cuenta, como en las tarjetas.
@DataClassName('LoanDetailsRow')
class LoanDetailsTable extends Table with AuditColumns {
  @override
  String get tableName => 'loan_details';

  TextColumn get accountId =>
      text().references(AccountTable, #id, onDelete: KeyAction.cascade)();

  /// Lo que prestó el banco.
  IntColumn get principal => integer()();

  /// Partes por millón; nula = sin intereses.
  IntColumn get interestRate => integer().nullable()();
  TextColumn get interestBasis => textEnum<InterestBasis>().nullable()();

  /// Número de cuotas.
  IntColumn get termCount => integer()();

  /// Cuota completa, con el seguro incluido.
  IntColumn get installment => integer()();
  IntColumn get insurance => integer().withDefault(const Constant(0))();

  /// Vencimiento de la primera cuota sin pagar al crearlo.
  TextColumn get firstDue => text().map(const LocalDateConverter())();

  /// Cuotas pagadas antes de usar la app.
  IntColumn get priorPaidCount => integer().withDefault(const Constant(0))();

  /// Esencial o flexible, como un recurrente.
  TextColumn get priority =>
      textEnum<RecurringPriority>().withDefault(const Constant('essential'))();

  /// Movimiento con el que entró el dinero, si se registró.
  TextColumn get disbursementId => text().nullable().references(
    TransactionTable,
    #id,
    onDelete: KeyAction.setNull,
  )();

  @override
  Set<Column<Object>> get primaryKey => {accountId};

  @override
  List<String> get customConstraints => [
    'CHECK (principal > 0)',
    'CHECK (term_count > 0)',
    'CHECK (installment > 0)',
    'CHECK (insurance >= 0)',
    'CHECK (prior_paid_count >= 0)',
    'CHECK ((interest_rate IS NULL) = (interest_basis IS NULL))',
  ];
}

/// Cómo se repartió un pago de un préstamo (v13). El resto es capital.
@DataClassName('LoanPaymentRow')
@TableIndex(name: 'idx_loan_payments_loan', columns: {#loanId})
class LoanPaymentTable extends Table {
  @override
  String get tableName => 'loan_payments';

  TextColumn get transactionId =>
      text().references(TransactionTable, #id, onDelete: KeyAction.cascade)();
  TextColumn get loanId =>
      text().references(AccountTable, #id, onDelete: KeyAction.cascade)();
  IntColumn get interest => integer()();
  IntColumn get insurance => integer().withDefault(const Constant(0))();
  TextColumn get kind =>
      textEnum<LoanPaymentKind>().withDefault(const Constant('installment'))();

  /// Cuota que queda desde un abono a capital; nula = la misma.
  IntColumn get newInstallment => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {transactionId};

  @override
  List<String> get customConstraints => [
    'CHECK (interest >= 0 AND insurance >= 0)',
    'CHECK (new_installment IS NULL OR new_installment > 0)',
  ];
}

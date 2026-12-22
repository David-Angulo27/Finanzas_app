import 'package:drift/drift.dart';

import '../../../domain/cards/installment_terms.dart';
import 'common.dart';
import 'currencies_table.dart';

/// Tasas de cambio usadas (v11, D67), para elegirlas otra vez. Son un
/// historial: cada movimiento guarda su propia copia, así que se pueden
/// borrar sin cambiar nada.
@DataClassName('ExchangeRateRow')
class ExchangeRateTable extends Table with AuditColumns {
  @override
  String get tableName => 'exchange_rates';

  TextColumn get id => text()();
  TextColumn get baseCode => text().references(CurrencyTable, #code)();
  TextColumn get quoteCode => text().references(CurrencyTable, #code)();

  /// Millonésimas de [quoteCode] por cada [baseCode].
  IntColumn get value => integer()();
  DateTimeColumn get lastUsedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {baseCode, quoteCode, value},
  ];

  @override
  List<String> get customConstraints => ['CHECK (value > 0)'];
}

/// Tasas de interés usadas (v11, D67), con la última nota que las explicaba.
@DataClassName('InterestRateRow')
class InterestRateTable extends Table with AuditColumns {
  @override
  String get tableName => 'interest_rates';

  TextColumn get id => text()();

  /// Partes por millón: 1,85 % = 18500.
  IntColumn get value => integer()();
  TextColumn get basis => textEnum<InterestBasis>()();
  TextColumn get note => text().nullable()();
  DateTimeColumn get lastUsedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {value, basis},
  ];

  @override
  List<String> get customConstraints => ['CHECK (value > 0)'];
}

/// Tasas de referencia automáticas (v15, D93): cuánto vale cada moneda frente
/// al dólar según su banco central, pedidas a Frankfurter una vez al día. Son
/// una caché: se reemplazan enteras al actualizar y ningún movimiento depende
/// de ellas (cada uno guarda su propia tasa).
@DataClassName('ReferenceRateRow')
class ReferenceRateTable extends Table {
  @override
  String get tableName => 'reference_rates';

  TextColumn get currencyCode => text().references(CurrencyTable, #code)();

  /// Millonésimas de [currencyCode] por cada dólar.
  IntColumn get perUsd => integer()();

  /// Día de la publicación (AAAA-MM-DD).
  TextColumn get rateDate => text().withLength(min: 10, max: 10)();

  /// Banco central que la publicó; nulo si es un promedio.
  TextColumn get provider => text().withLength(max: 20).nullable()();
  DateTimeColumn get fetchedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {currencyCode};

  @override
  List<String> get customConstraints => ['CHECK (per_usd > 0)'];
}

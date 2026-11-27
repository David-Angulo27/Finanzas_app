import 'package:drift/drift.dart';

/// Monedas disponibles. Se precarga con el catálogo de `Currencies` y existe
/// como tabla para que los movimientos puedan referenciarla con clave foránea.
@DataClassName('CurrencyRow')
class CurrencyTable extends Table {
  @override
  String get tableName => 'currencies';

  TextColumn get code => text().withLength(min: 3, max: 3)();
  TextColumn get name => text()();
  TextColumn get symbol => text()();
  IntColumn get minorUnits => integer()();
  IntColumn get displayDecimals => integer()();

  @override
  Set<Column<Object>> get primaryKey => {code};
}

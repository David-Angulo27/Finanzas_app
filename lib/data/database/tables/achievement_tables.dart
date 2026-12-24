import 'package:drift/drift.dart';

import 'common.dart';

/// Logros ganados (v23, D109): una fila por logro. Solo la cuenta y la fecha;
/// lo que los gana se calcula con los datos que ya hay.
@DataClassName('AchievementRow')
class AchievementTable extends Table with AuditColumns {
  @override
  String get tableName => 'achievements';

  /// Nombre del logro (`Achievement.name`).
  TextColumn get key => text().withLength(min: 1, max: 40)();

  /// Veces ganado; 0 = aún no.
  IntColumn get count => integer().withDefault(const Constant(0))();

  /// Veces ya celebradas en Inicio.
  IntColumn get celebrated => integer().withDefault(const Constant(0))();

  /// La primera vez que se ganó; vacío si ya lo tenía al llegar los logros.
  DateTimeColumn get earnedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {key};

  @override
  List<String> get customConstraints => [
    'CHECK (count >= 0)',
    'CHECK (celebrated >= 0)',
  ];
}

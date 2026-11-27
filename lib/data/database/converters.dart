import 'package:drift/drift.dart';

import '../../core/local_date.dart';

/// Guarda [LocalDate] como texto `yyyy-MM-dd`.
final class LocalDateConverter extends TypeConverter<LocalDate, String> {
  const LocalDateConverter();

  @override
  LocalDate fromSql(String fromDb) => LocalDate.parse(fromDb);

  @override
  String toSql(LocalDate value) => value.toIso();
}

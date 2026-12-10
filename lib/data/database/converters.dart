import 'package:drift/drift.dart';

import '../../core/local_date.dart';
import '../../domain/capture/capture.dart';

/// Guarda [LocalDate] como texto `yyyy-MM-dd`.
final class LocalDateConverter extends TypeConverter<LocalDate, String> {
  const LocalDateConverter();

  @override
  LocalDate fromSql(String fromDb) => LocalDate.parse(fromDb);

  @override
  String toSql(LocalDate value) => value.toIso();
}

/// Guarda un conjunto de identificadores separados por coma.
final class IdSetConverter extends TypeConverter<Set<String>, String> {
  const IdSetConverter();

  @override
  Set<String> fromSql(String fromDb) => {
    for (final id in fromDb.split(','))
      if (id.isNotEmpty) id,
  };

  @override
  String toSql(Set<String> value) => value.join(',');
}

/// Guarda las fuentes de un movimiento detectado separadas por coma.
final class CaptureSourcesConverter
    extends TypeConverter<Set<CaptureSource>, String> {
  const CaptureSourcesConverter();

  @override
  Set<CaptureSource> fromSql(String fromDb) => {
    for (final name in fromDb.split(','))
      ?CaptureSource.values.asNameMap()[name],
  };

  @override
  String toSql(Set<CaptureSource> value) => value.map((s) => s.name).join(',');
}

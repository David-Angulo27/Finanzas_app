import 'package:drift/drift.dart';

/// Columnas de auditoría compartidas por todas las entidades financieras.
///
/// - `createdAt` / `updatedAt`: permiten auditar cambios y, en el futuro,
///   sincronizar ("¿qué cambió desde la última vez?").
/// - `deletedAt`: borrado lógico. Un registro con historial nunca se borra
///   físicamente sin pasar por las reglas de integridad del dominio.
mixin AuditColumns on Table {
  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}

mixin SoftDeleteColumn on Table {
  DateTimeColumn get deletedAt => dateTime().nullable()();
}

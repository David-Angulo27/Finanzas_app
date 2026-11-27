import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzas_app/data/database/app_database.dart';

/// Base de datos SQLite real, pero en memoria: cada prueba empieza limpia y
/// nunca toca datos del usuario.
AppDatabase createTestDatabase() => AppDatabase(
  DatabaseConnection(
    NativeDatabase.memory(),
    // Evita temporizadores pendientes al cerrar en pruebas de widgets.
    closeStreamsSynchronously: true,
  ),
);

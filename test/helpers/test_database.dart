import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:finanzas_app/core/money/money.dart';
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

/// Pone [major] pesos de saldo inicial en "Efectivo", que nace en cero: sin
/// saldo no se puede gastar desde ella (D70).
Future<void> fundCash(AppDatabase db, [int major = 100000]) => db.customUpdate(
  "UPDATE accounts SET opening_balance = ? WHERE name = 'Efectivo'",
  variables: [Variable.withInt(Money.major(major, 'COP').minor)],
  updates: {db.accountTable},
);

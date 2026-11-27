import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../core/money/currency.dart';
import '../../domain/profile/user_profile.dart';
import 'tables/currencies_table.dart';
import 'tables/user_profile_table.dart';

part 'app_database.g.dart';

/// Base de datos local: la única fuente de verdad de la aplicación.
///
/// Tanto el "modo aplicación" como el "modo datos/tabla" leen y escriben aquí,
/// a través de consultas observables (streams) de Drift: un cambio hecho en un
/// modo aparece de inmediato en el otro.
@DriftDatabase(tables: [CurrencyTable, UserProfileTable])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Base de datos real del dispositivo (archivo `finanzas.sqlite` en el
  /// directorio de documentos de la app).
  factory AppDatabase.open() => AppDatabase(driftDatabase(name: 'finanzas'));

  /// Versión del esquema. Cada cambio de tablas incrementa este número y
  /// agrega un paso de migración; nunca se modifica un esquema publicado.
  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seedInitialData();
    },
    beforeOpen: (details) async {
      // SQLite no aplica claves foráneas a menos que se active en cada conexión.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _seedInitialData() async {
    await batch((b) {
      b.insertAll(currencyTable, [
        for (final c in Currencies.all)
          CurrencyTableCompanion.insert(
            code: c.code,
            name: c.name,
            symbol: c.symbol,
            minorUnits: c.minorUnits,
            displayDecimals: c.displayDecimals,
          ),
      ]);
      b.insert(
        userProfileTable,
        UserProfileTableCompanion.insert(
          id: const Value(1),
          mainCurrencyCode: Value(Currencies.cop.code),
          themePreference: const Value(ThemePreference.system),
        ),
      );
    });
  }
}

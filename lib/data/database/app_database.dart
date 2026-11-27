import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../domain/accounts/account.dart';
import '../../domain/categories/category.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/profile/user_profile.dart';
import 'app_database.steps.dart';
import 'converters.dart';
import 'tables/currencies_table.dart';
import 'tables/ledger_tables.dart';
import 'tables/user_profile_table.dart';

part 'app_database.g.dart';

/// Base de datos local: la única fuente de verdad de la aplicación.
///
/// Tanto el "modo aplicación" como el "modo datos/tabla" leen y escriben aquí,
/// a través de consultas observables (streams) de Drift: un cambio hecho en un
/// modo aparece de inmediato en el otro.
@DriftDatabase(
  tables: [
    CurrencyTable,
    UserProfileTable,
    AccountTable,
    CategoryTable,
    TransactionTable,
    EntryTable,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Base de datos real del dispositivo (archivo `finanzas.sqlite` en el
  /// directorio de documentos de la app).
  factory AppDatabase.open() => AppDatabase(driftDatabase(name: 'finanzas'));

  /// Versión del esquema. Cada cambio de tablas incrementa este número y
  /// agrega un paso de migración; nunca se modifica un esquema publicado.
  ///
  /// v1: monedas y perfil.
  /// v2: cuentas, categorías, operaciones y partidas.
  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await m.createAll();
      await _seedCurrenciesAndProfile();
      await _seedLedgerDefaults();
    },
    onUpgrade: stepByStep(
      from1To2: (m, schema) async {
        await m.createTable(schema.accounts);
        await m.createTable(schema.categories);
        await m.createTable(schema.transactions);
        await m.createTable(schema.entries);
        await m.createIndex(schema.idxTransactionsDate);
        await m.createIndex(schema.idxEntriesAccount);
        await m.createIndex(schema.idxEntriesTransaction);
        await _seedLedgerDefaults();
      },
    ),
    beforeOpen: (details) async {
      // SQLite no aplica claves foráneas a menos que se active en cada conexión.
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<void> _seedCurrenciesAndProfile() async {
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

  /// Cuenta "Efectivo" y categorías iniciales, para poder registrar el primer
  /// gasto sin configurar nada. Se usan SQL y valores simples (no las clases
  /// generadas) para que funcione igual en la migración desde v1.
  Future<void> _seedLedgerDefaults() async {
    final mainCurrency =
        (await customSelect(
          'SELECT main_currency_code FROM user_profile WHERE id = 1',
        ).getSingleOrNull())?.read<String>('main_currency_code') ??
        Currencies.cop.code;
    final today = LocalDate.fromDateTime(DateTime.now()).toIso();

    await customStatement(
      'INSERT INTO accounts (id, name, kind, currency_code, opening_balance, '
      'opening_date, sort_order) VALUES (?, ?, ?, ?, 0, ?, 0)',
      [newId(), 'Efectivo', AccountKind.cash.name, mainCurrency, today],
    );

    var order = 0;
    for (final (kind, list) in [
      (CategoryKind.expense, DefaultCategories.expense),
      (CategoryKind.income, DefaultCategories.income),
    ]) {
      for (final (name, emoji) in list) {
        await customStatement(
          'INSERT INTO categories (id, name, kind, emoji, sort_order) '
          'VALUES (?, ?, ?, ?, ?)',
          [newId(), name, kind.name, emoji, order++],
        );
      }
    }
  }
}

// ignore_for_file: unused_local_variable, unused_import
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:flutter_test/flutter_test.dart';

import 'generated/schema.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() {
    verifier = SchemaVerifier(GeneratedHelper());
  });

  group('el esquema resultante de cada migración es idéntico al de una instalación nueva', () {
    const versions = GeneratedHelper.versions;
    for (final (i, fromVersion) in versions.indexed) {
      group('desde v$fromVersion', () {
        for (final toVersion in versions.skip(i + 1)) {
          test('hasta v$toVersion', () async {
            final schema = await verifier.schemaAt(fromVersion);
            final db = AppDatabase(schema.newConnection());
            await verifier.migrateAndValidate(db, toVersion);
            await db.close();
          });
        }
      });
    }
  });

  test(
    'v1 → v2 conserva el perfil y crea Efectivo en la moneda del usuario',
    () async {
      final schema = await verifier.schemaAt(1);
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0),"
          "('USD','Dólar estadounidense','US\$',2,2)",
        )
        ..execute(
          'INSERT INTO user_profile (id, display_name, avatar_key, '
          'main_currency_code, theme_preference, onboarding_completed, '
          "created_at, updated_at) VALUES (1, 'David', 'emoji:🍄', 'USD', "
          "'dark', 1, '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 2);

      // SQL directo: las clases generadas son las del esquema actual y tienen
      // columnas que en v2 todavía no existen.
      final profile = await db
          .customSelect(
            'SELECT display_name, avatar_key, main_currency_code, '
            'onboarding_completed FROM user_profile',
          )
          .getSingle();
      expect(profile.read<String>('display_name'), 'David');
      expect(profile.read<String>('avatar_key'), 'emoji:🍄');
      expect(profile.read<String>('main_currency_code'), 'USD');
      expect(profile.read<bool>('onboarding_completed'), isTrue);

      final accounts = await db.select(db.accountTable).get();
      expect(accounts.single.name, 'Efectivo');
      expect(accounts.single.currencyCode, 'USD');
      expect(accounts.single.openingBalance, 0);

      final categories = await db.select(db.categoryTable).get();
      expect(
        categories.map((c) => c.name),
        containsAll(['Alimentación', 'Ahorro', 'Trabajo']),
      );

      await db.close();
    },
  );

  test('v2 → v3 conserva cuentas y movimientos, y agrega las categorías de '
      'tarjeta sin duplicar las del usuario', () async {
    final schema = await verifier.schemaAt(2);
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute(
        'INSERT INTO user_profile (id, main_currency_code, '
        'theme_preference, onboarding_completed, created_at, updated_at) '
        "VALUES (1, 'COP', 'system', 1, '2026-11-26T10:00:00', "
        "'2026-11-26T10:00:00')",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, sort_order, created_at, updated_at) '
        "VALUES ('a1', 'Efectivo', 'cash', 'COP', 5000000, '2026-11-01', 0, "
        "'2026-11-26T10:00:00', '2026-11-26T10:00:00')",
      )
      ..execute(
        'INSERT INTO categories (id, name, kind, emoji, sort_order, '
        'created_at, updated_at) VALUES '
        "('c1', 'Alimentación', 'expense', '🍽️', 0, "
        "'2026-11-26T10:00:00', '2026-11-26T10:00:00'), "
        "('c2', 'Cuota de manejo', 'expense', '🏧', 1, "
        "'2026-11-26T10:00:00', '2026-11-26T10:00:00')",
      )
      ..execute(
        'INSERT INTO transactions (id, type, date, category_id, '
        "created_at, updated_at) VALUES ('t1', 'expense', '2026-11-20', "
        "'c1', '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
      )
      ..execute(
        'INSERT INTO entries (id, transaction_id, account_id, amount, '
        "currency_code) VALUES ('e1', 't1', 'a1', -1500000, 'COP')",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 3);

    final account = await db.select(db.accountTable).getSingle();
    expect(account.openingBalance, 5000000);
    final entry = await db.select(db.entryTable).getSingle();
    expect(entry.amount, -1500000);

    final categories = await db.select(db.categoryTable).get();
    final fees = categories.where((c) => c.name == 'Cuota de manejo');
    expect(fees, hasLength(1));
    expect(fees.single.emoji, '🏧', reason: 'se conserva la del usuario');
    expect(categories.map((c) => c.name), contains('Intereses y comisiones'));
    expect(await db.select(db.cardDetailsTable).get(), isEmpty);

    await db.close();
  });

  test(
    'v3 → v4 conserva movimientos y perfil, y activa las notificaciones',
    () async {
      final schema = await verifier.schemaAt(3);
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO user_profile (id, display_name, main_currency_code, '
          'theme_preference, onboarding_completed, created_at, updated_at) '
          "VALUES (1, 'David', 'COP', 'dark', 1, '2026-11-26T10:00:00', "
          "'2026-11-26T10:00:00')",
        )
        ..execute(
          'INSERT INTO accounts (id, name, kind, currency_code, '
          'opening_balance, opening_date, sort_order, created_at, updated_at) '
          "VALUES ('a1', 'Efectivo', 'cash', 'COP', 0, '2026-11-01', 0, "
          "'2026-11-26T10:00:00', '2026-11-26T10:00:00')",
        )
        ..execute(
          'INSERT INTO categories (id, name, kind, emoji, sort_order, '
          "created_at, updated_at) VALUES ('c1', 'Alimentación', 'expense', "
          "'🍽️', 0, '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
        )
        ..execute(
          'INSERT INTO transactions (id, type, date, category_id, '
          "created_at, updated_at) VALUES ('t1', 'expense', '2026-11-20', "
          "'c1', '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
        )
        ..execute(
          'INSERT INTO entries (id, transaction_id, account_id, amount, '
          "currency_code) VALUES ('e1', 't1', 'a1', -800000, 'COP')",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 4);

      final tx = await db.select(db.transactionTable).getSingle();
      expect(tx.recurringRuleId, equals(null));
      expect((await db.select(db.entryTable).getSingle()).amount, -800000);
      final profile = await db.select(db.userProfileTable).getSingle();
      expect(profile.displayName, 'David');
      expect(profile.notificationsEnabled, isTrue);
      expect(await db.select(db.budgetTable).get(), isEmpty);

      await db.close();
    },
  );

  test('v4 → v5 conserva movimientos y presupuestos, y admite tarjetas '
      'débito con solo 4 dígitos', () async {
    final schema = await verifier.schemaAt(4);
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, sort_order, created_at, updated_at) '
        "VALUES ('a1', 'Bancolombia', 'savings', 'COP', 100000000, "
        "'2026-11-01', 0, '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
      )
      ..execute(
        'INSERT INTO categories (id, name, kind, emoji, sort_order, '
        "created_at, updated_at) VALUES ('c1', 'Alimentación', 'expense', "
        "'🍽️', 0, '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
      )
      ..execute(
        'INSERT INTO transactions (id, type, date, category_id, '
        "created_at, updated_at) VALUES ('t1', 'expense', '2026-11-20', "
        "'c1', '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
      )
      ..execute(
        'INSERT INTO entries (id, transaction_id, account_id, amount, '
        "currency_code) VALUES ('e1', 't1', 'a1', -800000, 'COP')",
      )
      ..execute(
        'INSERT INTO budgets (id, category_id, limit_amount, currency_code, '
        "alert_percent, created_at, updated_at) VALUES ('b1', 'c1', "
        "50000000, 'COP', 80, '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 5);

    final tx = await db.select(db.transactionTable).getSingle();
    expect(tx.debitCardId, equals(null));
    expect((await db.select(db.entryTable).getSingle()).amount, -800000);
    expect(await db.select(db.budgetTable).get(), hasLength(1));

    Future<void> insertCard(String id, String? digits) => db
        .into(db.debitCardTable)
        .insert(
          DebitCardTableCompanion.insert(
            id: id,
            accountId: 'a1',
            name: 'Débito',
            lastDigits: Value(digits),
          ),
        );
    await insertCard('d1', '1234');
    await insertCard('d2', null);
    // El número completo o letras no caben: la base de datos lo impide.
    await expectLater(insertCard('d3', '4111111111111111'), throwsA(anything));
    await expectLater(insertCard('d4', '12a4'), throwsA(anything));
    expect(await db.select(db.debitCardTable).get(), hasLength(2));

    await db.close();
  });

  test(
    'v5 → v6 conserva movimientos y agrega los lotes de importación',
    () async {
      final schema = await verifier.schemaAt(5);
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO accounts (id, name, kind, currency_code, '
          'opening_balance, opening_date, sort_order, created_at, updated_at) '
          "VALUES ('a1', 'Bancolombia', 'savings', 'COP', 100000000, "
          "'2026-11-01', 0, '2026-11-26T10:00:00', '2026-11-26T10:00:00')",
        )
        ..execute(
          'INSERT INTO transactions (id, type, date, created_at, updated_at) '
          "VALUES ('t1', 'income', '2026-11-20', '2026-11-26T10:00:00', "
          "'2026-11-26T10:00:00')",
        )
        ..execute(
          'INSERT INTO entries (id, transaction_id, account_id, amount, '
          "currency_code) VALUES ('e1', 't1', 'a1', 800000, 'COP')",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 6);

      final tx = await db.select(db.transactionTable).getSingle();
      expect(tx.importBatchId, equals(null));
      expect((await db.select(db.entryTable).getSingle()).amount, 800000);
      expect(await db.select(db.importBatchTable).get(), isEmpty);

      await db.close();
    },
  );
}

// ignore_for_file: unused_local_variable, unused_import
import 'package:drift/drift.dart';
import 'package:drift_dev/api/migrations_native.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/database/converters.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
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

      final account = await db
          .customSelect('SELECT * FROM accounts')
          .getSingle();
      expect(account.read<String>('name'), 'Efectivo');
      expect(account.read<String>('currency_code'), 'USD');
      expect(account.read<int>('opening_balance'), 0);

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

    final account = await db
        .customSelect('SELECT opening_balance FROM accounts')
        .getSingle();
    expect(account.read<int>('opening_balance'), 5000000);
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
      // La tabla cambió en v15: se lee solo lo que había en v4.
      final profile = await db
          .customSelect(
            'SELECT display_name, notifications_enabled FROM user_profile',
          )
          .getSingle();
      expect(profile.read<String>('display_name'), 'David');
      expect(profile.read<bool>('notifications_enabled'), isTrue);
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

  test('v6 → v7 conserva movimientos y compras a cuotas, y admite planes '
      'anteriores a la app', () async {
    final schema = await verifier.schemaAt(6);
    const now = "'2026-11-26T10:00:00'";
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, sort_order, created_at, updated_at) '
        "VALUES ('visa', 'Visa', 'creditCard', 'COP', -50000000, "
        "'2026-11-01', 0, $now, $now)",
      )
      ..execute(
        'INSERT INTO card_details (account_id, credit_limit, statement_day, '
        "due_day, created_at, updated_at) VALUES ('visa', 300000000, 30, 15, "
        '$now, $now)',
      )
      ..execute(
        'INSERT INTO transactions (id, type, date, created_at, updated_at) '
        "VALUES ('t1', 'expense', '2026-11-20', $now, $now)",
      )
      ..execute(
        'INSERT INTO entries (id, transaction_id, account_id, amount, '
        "currency_code) VALUES ('e1', 't1', 'visa', -30000000, 'COP')",
      )
      ..execute(
        'INSERT INTO installment_plans (id, transaction_id, card_id, '
        "created_at, updated_at) VALUES ('p1', 't1', 'visa', $now, $now)",
      )
      ..execute(
        'INSERT INTO installments (id, plan_id, number, due_date, principal) '
        "VALUES ('i1', 'p1', 1, '2026-12-15', 15000000), "
        "('i2', 'p1', 2, '2027-01-15', 15000000)",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 7);

    final tx = await db.select(db.transactionTable).getSingle();
    expect(tx.refundOfId, equals(null));
    expect((await db.select(db.entryTable).getSingle()).amount, -30000000);
    // Sin las clases de Drift: esperan las columnas de versiones posteriores.
    final plan = await db
        .customSelect('SELECT * FROM installment_plans')
        .getSingle();
    expect(plan.read<String>('transaction_id'), 't1');
    expect(plan.read<int>('prior_paid_count'), 0);
    expect(await db.select(db.installmentTable).get(), hasLength(2));
    // Un plan anterior a la app no tiene compra.
    await db
        .into(db.installmentPlanTable)
        .insert(
          InstallmentPlanTableCompanion.insert(
            id: 'p2',
            cardId: 'visa',
            description: const Value('Nevera'),
            priorPaidCount: const Value(4),
          ),
        );
    expect(
      await db.customSelect('SELECT id FROM installment_plans').get(),
      hasLength(2),
    );
    for (final table in [
      'reconciliations',
      'people',
      'debt_details',
      'shared_expense_parts',
      'attachments',
    ]) {
      final n = await db
          .customSelect('SELECT COUNT(*) AS n FROM $table')
          .getSingle();
      expect(n.read<int>('n'), 0, reason: table);
    }

    await db.close();
  });

  test('v7 → v8 conserva los recurrentes (también los pausados) y los deja '
      'como esenciales', () async {
    final schema = await verifier.schemaAt(7);
    const now = "'2026-11-26T10:00:00'";
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, sort_order, created_at, updated_at) '
        "VALUES ('bank', 'Banco', 'bank', 'COP', 500000000, '2026-11-01', 0, "
        '$now, $now)',
      )
      ..execute(
        'INSERT INTO categories (id, name, kind, emoji, sort_order, '
        "created_at, updated_at) VALUES ('home', 'Vivienda', 'expense', "
        "'🏠', 0, $now, $now)",
      )
      ..execute(
        'INSERT INTO recurring_rules (id, type, amount, currency_code, '
        'account_id, category_id, description, frequency, start_date, '
        'next_date, is_automatic, paused_at, created_at, updated_at) VALUES '
        "('r1', 'expense', 150000000, 'COP', 'bank', 'home', 'Arriendo', "
        "'monthly', '2026-11-05', '2026-12-05', 0, NULL, $now, $now), "
        "('r2', 'expense', 4500000, 'COP', 'bank', 'home', 'Streaming', "
        "'monthly', '2026-11-10', '2026-12-10', 1, $now, $now, $now)",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 8);

    // La tabla cambió en v19: se lee solo lo que había en v8.
    final rules = await db
        .customSelect(
          'SELECT description, priority, paused_at, is_automatic, amount '
          'FROM recurring_rules ORDER BY id',
        )
        .get();
    expect(rules.map((r) => r.read<String>('description')), [
      'Arriendo',
      'Streaming',
    ]);
    expect(
      rules.map((r) => r.read<String>('priority')),
      everyElement(RecurringPriority.essential.name),
    );
    expect(rules[0].readNullable<String>('paused_at'), equals(null));
    expect(rules[1].data['paused_at'], isA<Object>());
    expect(rules[1].read<bool>('is_automatic'), isTrue);
    expect(rules[0].read<int>('amount'), 150000000);

    await db.close();
  });

  test('v8 → v9 da entidad y color a las cuentas sin tocar sus datos, y se '
      'puede repetir (D63)', () async {
    final schema = await verifier.schemaAt(8);
    const at = "'2026-11-26T10:00:00', '2026-11-26T10:00:00'";
    String account(String id, String name, String kind, [String? bank]) =>
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, institution, sort_order, created_at, '
        "updated_at) VALUES ('$id', '$name', '$kind', 'COP', 12345, "
        "'2026-11-01', ${bank == null ? 'NULL' : "'$bank'"}, 0, $at)";
    schema.rawDatabase.execute(
      "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
    );
    for (final sql in [
      account('cash', 'Efectivo', 'cash'),
      account('name', 'Bancolombia Jóvenes', 'savings'),
      account('bank', 'Nómina', 'savings', 'Davivienda'),
      account('typo', 'Bancolonbia', 'bank'),
      account('other', 'Mi alcancía', 'bank', 'Cooperativa X'),
      account('card', 'Nu Mastercard', 'creditCard'),
      account('debt', 'Nequi de Ana', 'personPayable'),
    ]) {
      schema.rawDatabase.execute(sql);
    }

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 9);

    Future<Map<String, List<Object?>>> looks() async => {
      for (final r in await db.customSelect('SELECT * FROM accounts').get())
        r.read<String>('id'): [
          r.readNullable<String>('institution_id'),
          r.readNullable<String>('initials'),
          r.readNullable<String>('color_token'),
          r.readNullable<String>('network_id'),
        ],
    };
    final migrated = await looks();
    expect(migrated, {
      'cash': [null, null, 'esmeralda', null],
      'name': ['bancolombia', 'BC', 'noche', null],
      'bank': ['davivienda', 'DV', 'carmesi', null],
      // Parecido, pero no seguro: no se supone.
      'typo': [null, 'BA', 'grafito', null],
      'other': [null, 'CX', 'grafito', null],
      'card': ['nu', null, 'uva', 'mastercard'],
      'debt': [null, null, null, null],
    });
    final rows = await db.customSelect('SELECT * FROM accounts').get();
    for (final r in rows) {
      expect(r.read<int>('opening_balance'), 12345);
      expect(
        r.read<bool>('institution_manual'),
        r.readNullable<String>('institution') != null,
        reason: 'lo que escribió el usuario no se sobrescribe',
      );
      expect(r.read<bool>('color_manual'), isFalse);
    }
    expect(
      rows.map((r) => r.read<String>('name')),
      containsAll(['Nómina', 'Mi alcancía']),
    );
    expect(
      rows.map((r) => r.readNullable<String>('institution')),
      containsAll(['Davivienda', 'Cooperativa X']),
    );

    // Repetirla no cambia nada, ni lo que el usuario eligió después.
    await db.customStatement(
      "UPDATE accounts SET color_token = 'sol', color_manual = 1 "
      "WHERE id = 'name'",
    );
    final before = await looks();
    await db.fillMissingLooks();
    expect(await looks(), before);

    await db.close();
  });

  test('v9 → v10 agrega la captura sin tocar cuentas, saldos ni recurrentes '
      '(D66)', () async {
    final schema = await verifier.schemaAt(9);
    const at = "'2026-12-09T10:00:00', '2026-12-09T10:00:00'";
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute(
        'INSERT INTO user_profile (id, main_currency_code, theme_preference, '
        'onboarding_completed, notifications_enabled, created_at, updated_at) '
        "VALUES (1, 'COP', 'system', 1, 0, $at)",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, initials, color_token, sort_order, '
        "created_at, updated_at) VALUES ('bank', 'Banco', 'bank', 'COP', "
        "500000000, '2026-11-01', 'BA', 'sol', 0, $at)",
      )
      ..execute(
        'INSERT INTO categories (id, name, kind, emoji, sort_order, '
        "created_at, updated_at) VALUES ('fun', 'Ocio', 'expense', '🎬', 0, "
        '$at)',
      )
      ..execute(
        'INSERT INTO recurring_rules (id, type, amount, currency_code, '
        'account_id, category_id, description, frequency, start_date, '
        'next_date, is_automatic, priority, created_at, updated_at) VALUES '
        "('r1', 'expense', 4500000, 'COP', 'bank', 'fun', 'Netflix', "
        "'monthly', '2026-11-12', '2026-12-12', 0, 'flexible', $at)",
      )
      ..execute(
        'INSERT INTO transactions (id, type, date, category_id, '
        "created_at, updated_at) VALUES ('t1', 'expense', '2026-12-01', "
        "'fun', $at)",
      )
      ..execute(
        'INSERT INTO entries (id, transaction_id, account_id, amount, '
        "currency_code) VALUES ('e1', 't1', 'bank', -2500000, 'COP')",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 10);

    final account = await db.select(db.accountTable).getSingle();
    expect(account.openingBalance, 500000000);
    expect(account.colorToken, 'sol');
    expect(account.lastDigits, equals(null));
    expect((await db.select(db.entryTable).getSingle()).amount, -2500000);
    // La tabla cambió en v19: se lee solo lo que había en v10.
    final rule = await db
        .customSelect('SELECT description, priority FROM recurring_rules')
        .getSingle();
    expect(rule.read<String>('description'), 'Netflix');
    expect(rule.read<String>('priority'), RecurringPriority.flexible.name);
    // La tabla cambió en v15: se lee solo lo que había en v10.
    final profile = await db
        .customSelect('SELECT notifications_enabled FROM user_profile')
        .getSingle();
    expect(profile.read<bool>('notifications_enabled'), isFalse);

    // Los ajustes nuevos quedan creados, y la captura apagada.
    // La tabla cambió en v14: se lee solo lo que había en v10.
    final capture = await db
        .customSelect('SELECT is_enabled FROM capture_preferences')
        .getSingle();
    expect(capture.read<bool>('is_enabled'), isFalse);
    expect(
      (await db.select(db.notificationPreferencesTable).getSingle()).backup,
      isTrue,
    );
    expect(await db.select(db.detectedTransactionTable).get(), isEmpty);

    await db.close();
  });

  test('v10 → v11 agrega divisas e intereses sin tocar lo registrado '
      '(D67)', () async {
    final schema = await verifier.schemaAt(10);
    const at = "'2026-12-09T10:00:00', '2026-12-09T10:00:00'";
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, sort_order, created_at, updated_at) '
        "VALUES ('visa', 'Visa', 'creditCard', 'COP', 0, '2026-11-01', 0, "
        '$at)',
      )
      ..execute(
        'INSERT INTO transactions (id, type, date, created_at, updated_at) '
        "VALUES ('t1', 'expense', '2026-12-01', $at)",
      )
      ..execute(
        'INSERT INTO entries (id, transaction_id, account_id, amount, '
        "currency_code) VALUES ('e1', 't1', 'visa', -90000000, 'COP')",
      )
      ..execute(
        'INSERT INTO installment_plans (id, transaction_id, card_id, '
        "created_at, updated_at) VALUES ('p1', 't1', 'visa', $at)",
      )
      ..execute(
        'INSERT INTO installments (id, plan_id, number, due_date, principal, '
        "paid_manually_on) VALUES ('i1', 'p1', 1, '2027-01-15', 90000000, "
        "'2026-12-05')",
      )
      ..execute(
        'INSERT INTO recurring_rules (id, type, amount, currency_code, '
        'account_id, frequency, start_date, next_date, created_at, '
        "updated_at) VALUES ('r1', 'expense', 4500000, 'COP', 'visa', "
        "'monthly', '2026-11-12', '2026-12-12', $at)",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 11);

    expect((await db.select(db.entryTable).getSingle()).amount, -90000000);
    final tx = await db.select(db.transactionTable).getSingle();
    expect(tx.originalAmount, equals(null));
    expect(tx.exchangeRate, equals(null));
    // Las compras a cuotas que ya existían quedan a tasa cero.
    // Sin las clases de Drift: esperan las columnas de versiones posteriores.
    final plan = await db
        .customSelect('SELECT * FROM installment_plans')
        .getSingle();
    expect(plan.data['interest_rate'], equals(null));
    expect(plan.read<int>('interest_from'), 1);
    final installment = await db.select(db.installmentTable).getSingle();
    expect(installment.principal, 90000000);
    expect(installment.paidManuallyOn.toString(), contains('2026'));
    expect(installment.interestTransactionId, equals(null));
    // La tabla cambió en v19: se lee solo lo que había en v11.
    final rule = await db
        .customSelect('SELECT amount, original_currency FROM recurring_rules')
        .getSingle();
    expect(rule.read<int>('amount'), 4500000);
    expect(rule.readNullable<String>('original_currency'), equals(null));
    expect(await db.select(db.exchangeRateTable).get(), isEmpty);
    expect(await db.select(db.interestRateTable).get(), isEmpty);

    await db.close();
  });

  test('v11 → v12 deja como esenciales las compras a cuotas (D68)', () async {
    final schema = await verifier.schemaAt(11);
    const at = "'2026-12-10T10:00:00', '2026-12-10T10:00:00'";
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, sort_order, created_at, updated_at) '
        "VALUES ('visa', 'Visa', 'creditCard', 'COP', -50000000, "
        "'2026-11-01', 0, $at)",
      )
      ..execute(
        'INSERT INTO installment_plans (id, card_id, description, '
        'interest_rate, interest_basis, interest_from, note, '
        "created_at, updated_at) VALUES ('p1', 'visa', 'Nevera', 18500, "
        "'monthly', 2, 'Primer mes gratis', $at)",
      )
      ..execute(
        'INSERT INTO installments (id, plan_id, number, due_date, principal) '
        "VALUES ('i1', 'p1', 1, '2027-01-15', 50000000)",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 12);

    final plan = await db.select(db.installmentPlanTable).getSingle();
    expect(plan.priority.name, 'essential');
    expect(plan.interestRate, 18500);
    expect(plan.interestFrom, 2);
    expect(plan.note, 'Primer mes gratis');
    expect(
      (await db.select(db.installmentTable).getSingle()).principal,
      50000000,
    );

    await db.close();
  });

  test('v12 → v13 agrega los préstamos sin tocar lo demás (D68)', () async {
    final schema = await verifier.schemaAt(12);
    const at = "'2026-12-10T10:00:00', '2026-12-10T10:00:00'";
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, sort_order, created_at, updated_at) '
        "VALUES ('banco', 'Bancolombia', 'bank', 'COP', 50000000, "
        "'2026-11-01', 0, $at)",
      )
      ..execute(
        'INSERT INTO transactions (id, type, date, created_at, updated_at) '
        "VALUES ('t1', 'adjustment', '2026-11-02', $at)",
      )
      ..execute(
        'INSERT INTO entries (id, transaction_id, account_id, amount, '
        "currency_code) VALUES ('e1', 't1', 'banco', -1000000, 'COP')",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 13);

    expect((await db.select(db.accountTable).getSingle()).name, 'Bancolombia');
    expect((await db.select(db.entryTable).getSingle()).amount, -1000000);
    expect(await db.select(db.loanDetailsTable).get(), isEmpty);
    expect(await db.select(db.loanPaymentTable).get(), isEmpty);

    await db.close();
  });

  test('v13 → v14 saca las apps de mensajes y conserva lo detectado '
      '(D76)', () async {
    for (final (packages, sms, banks, invited) in [
      // Las de fábrica.
      (null, 1, <String>{}, true),
      (
        'default,com.samsung.android.messaging,com.nequi.MobileApp',
        1,
        {'com.nequi.MobileApp'},
        true,
      ),
      // No leía SMS: no hay nada que ofrecerle.
      ('', 0, <String>{}, false),
    ]) {
      final schema = await verifier.schemaAt(13);
      const at = "'2026-12-10T10:00:00', '2026-12-10T10:00:00'";
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO capture_preferences (id, is_enabled, sms_enabled, '
          'wallet_enabled, packages, tolerance_percent, intro_seen_at, '
          'created_at, updated_at) VALUES (1, 1, ?, 1, ?, 7, '
          "'2026-12-01T10:00:00', $at)",
          [sms, packages],
        )
        ..execute(
          'INSERT INTO detected_transactions (id, sources, type, amount, '
          'currency_code, merchant, occurred_at, received_at, confidence, '
          'layer, fingerprint, created_at, updated_at) VALUES '
          "('d1', 'sms', 'expense', 4590000, 'COP', 'RAPPI', "
          "'2026-12-09T10:00:00', '2026-12-09T10:00:00', 'high', 'template', "
          "'out', $at)",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 14);

      // La tabla cambió en v17: se lee solo lo que había en v14.
      final prefs = await db
          .customSelect(
            'SELECT is_enabled, wallet_enabled, sms_enabled, '
            'sms_invite_pending, bank_apps, tolerance_percent, intro_seen_at '
            'FROM capture_preferences',
          )
          .getSingle();
      expect(prefs.read<bool>('is_enabled'), isTrue);
      expect(prefs.read<bool>('wallet_enabled'), isTrue);
      expect(prefs.read<bool>('sms_enabled'), isFalse);
      expect(prefs.read<bool>('sms_invite_pending'), invited);
      expect(
        const IdSetConverter().fromSql(prefs.read<String>('bank_apps')),
        banks,
      );
      expect(prefs.read<int>('tolerance_percent'), 7);
      expect(prefs.read<DateTime?>('intro_seen_at')?.year, 2026);
      final kept = await db.select(db.detectedTransactionTable).getSingle();
      expect((kept.amount, kept.merchant), (4590000, 'RAPPI'));

      await db.close();
    }
  });

  test('v14 → v15 agrega las monedas nuevas sin tocar las de antes ni lo '
      'registrado (D93)', () async {
    final schema = await verifier.schemaAt(14);
    const at = "'2026-12-10T10:00:00', '2026-12-10T10:00:00'";
    schema.rawDatabase
      ..execute(
        "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
      )
      ..execute("INSERT INTO currencies VALUES ('USD','Dólar','US\$',2,2)")
      ..execute(
        'INSERT INTO user_profile (id, display_name, main_currency_code, '
        "created_at, updated_at) VALUES (1, 'Ana', 'USD', $at)",
      )
      ..execute(
        'INSERT INTO accounts (id, name, kind, currency_code, '
        'opening_balance, opening_date, sort_order, created_at, updated_at) '
        "VALUES ('banco', 'Bancolombia', 'bank', 'COP', 50000000, "
        "'2026-11-01', 0, $at)",
      )
      ..execute(
        'INSERT INTO exchange_rates (id, base_code, quote_code, value, '
        'last_used_at, created_at, updated_at) VALUES '
        "('r1', 'USD', 'COP', 4100250000, '2026-12-01T10:00:00', $at)",
      );

    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 15);

    final codes = {
      for (final c in await db.select(db.currencyTable).get()) c.code: c,
    };
    expect(codes.keys, containsAll(['COP', 'USD', 'EUR', 'MXN', 'CLP']));
    // Las que ya estaban no cambian.
    expect(codes['USD']!.name, 'Dólar');
    expect(codes['CLP']!.minorUnits, 0);
    // Solo las columnas de v15: el perfil de hoy tiene más (D109).
    final profile = await db
        .customSelect(
          'SELECT display_name, main_currency_code, auto_exchange_rates '
          'FROM user_profile',
        )
        .getSingle();
    expect(profile.read<String>('display_name'), 'Ana');
    expect(profile.read<String>('main_currency_code'), 'USD');
    expect(profile.read<bool>('auto_exchange_rates'), isTrue);
    expect((await db.select(db.accountTable).getSingle()).name, 'Bancolombia');
    final rate = await db.select(db.exchangeRateTable).getSingle();
    expect(
      (rate.baseCode, rate.quoteCode, rate.value),
      ('USD', 'COP', 4100250000),
    );
    expect(await db.select(db.referenceRateTable).get(), isEmpty);

    await db.close();
  });

  test(
    'v15 → v16 agrega la llave Bre-B vacía sin tocar las cuentas (D96)',
    () async {
      final schema = await verifier.schemaAt(15);
      const at = "'2026-12-10T10:00:00', '2026-12-10T10:00:00'";
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO accounts (id, name, kind, currency_code, '
          'opening_balance, opening_date, last_digits, sort_order, created_at, '
          'updated_at) VALUES '
          "('banco', 'Bancolombia', 'bank', 'COP', 50000000, '2026-11-01', "
          "'1234', 0, $at)",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 16);

      final account = await db.select(db.accountTable).getSingle();
      expect(account.name, 'Bancolombia');
      expect(account.openingBalance, 50000000);
      expect(account.lastDigits, '1234');
      expect(account.paymentKeyType, equals(null));
      expect(account.paymentKey, equals(null));

      await db.close();
    },
  );

  test(
    'v16 → v17 cuenta desde cero la presentación de la bandeja (D97)',
    () async {
      final schema = await verifier.schemaAt(16);
      const at = "'2026-12-10T10:00:00', '2026-12-10T10:00:00'";
      schema.rawDatabase.execute(
        'INSERT INTO capture_preferences (id, is_enabled, sms_enabled, '
        'created_at, updated_at) VALUES (1, 1, 1, $at)',
      );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 17);

      final prefs = await db.select(db.capturePreferencesTable).getSingle();
      expect(prefs.homeIntroShows, 0);
      expect(prefs.isEnabled, isTrue);
      expect(prefs.smsEnabled, isTrue);

      await db.close();
    },
  );

  test(
    'v18 → v19 deja los recurrentes como antes y el historial vacío (D101)',
    () async {
      final schema = await verifier.schemaAt(18);
      const at = "'2026-12-10T10:00:00', '2026-12-10T10:00:00'";
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO accounts (id, name, kind, currency_code, '
          'opening_balance, opening_date, sort_order, created_at, updated_at) '
          "VALUES ('banco', 'Banco', 'bank', 'COP', 50000000, '2026-11-01', 0, "
          '$at), '
          "('bolsillo', 'Ahorros', 'savings', 'COP', 0, '2026-11-01', 1, $at)",
        )
        ..execute(
          'INSERT INTO recurring_rules (id, type, amount, currency_code, '
          'account_id, to_account_id, description, frequency, start_date, '
          'next_date, created_at, updated_at) VALUES '
          "('r1', 'transfer', 10000000, 'COP', 'banco', 'bolsillo', 'Ahorro', "
          "'monthly', '2026-11-05', '2026-12-05', $at)",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 19);

      final rule = await db.select(db.recurringRuleTable).getSingle();
      expect(rule.description, 'Ahorro');
      expect(rule.amount, 10000000);
      expect(rule.isSavings, isFalse);
      expect(await db.select(db.recurringOccurrenceTable).get(), isEmpty);

      await db.close();
    },
  );

  test(
    'v19 → v20 conserva los movimientos y crea las facturas vacías (D102)',
    () async {
      final schema = await verifier.schemaAt(19);
      const at = "'2026-12-20T10:00:00', '2026-12-20T10:00:00'";
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO transactions (id, type, date, description, created_at, '
          "updated_at) VALUES ('t1', 'expense', '2026-12-20', 'Mercado', $at)",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 20);

      final moves = await db
          .customSelect('SELECT id, description FROM transactions')
          .get();
      expect(moves.single.read<String>('description'), 'Mercado');
      expect(await db.select(db.invoiceTable).get(), isEmpty);
      await db
          .into(db.invoiceTable)
          .insert(
            InvoiceTableCompanion.insert(
              transactionId: 't1',
              cufe: const Value('abc123'),
            ),
          );
      expect((await db.select(db.invoiceTable).getSingle()).cufe, 'abc123');

      await db.close();
    },
  );

  test(
    'v20 → v21 deja los recurrentes y las tarjetas como antes (D104)',
    () async {
      final schema = await verifier.schemaAt(20);
      const at = "'2026-12-20T10:00:00', '2026-12-20T10:00:00'";
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO accounts (id, name, kind, currency_code, '
          'opening_balance, opening_date, sort_order, created_at, updated_at) '
          "VALUES ('banco', 'Banco', 'bank', 'COP', 50000000, '2026-11-01', 0, "
          '$at)',
        )
        ..execute(
          'INSERT INTO debit_cards (id, account_id, name, last_digits, '
          "created_at, updated_at) VALUES ('d1', 'banco', 'Débito', '1234', "
          '$at)',
        )
        ..execute(
          'INSERT INTO recurring_rules (id, type, amount, currency_code, '
          'account_id, description, frequency, start_date, next_date, '
          'created_at, updated_at) VALUES '
          "('r1', 'expense', 4500000, 'COP', 'banco', 'Netflix', 'monthly', "
          "'2026-11-05', '2026-12-05', $at)",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 21);

      final rule = await db.select(db.recurringRuleTable).getSingle();
      expect(rule.description, 'Netflix');
      expect(rule.amount, 4500000);
      expect(rule.debitCardId, equals(null));
      final card = await db.select(db.debitCardTable).getSingle();
      expect(card.lastDigits, '1234');
      expect(card.separateSince, equals(null));
      expect(await db.select(db.cardPocketMoveTable).get(), isEmpty);

      await db.close();
    },
  );

  test(
    'v21 → v22: los movimientos de antes quedan sin 4×1.000 (D106)',
    () async {
      final schema = await verifier.schemaAt(21);
      const at = "'2026-12-20T10:00:00', '2026-12-20T10:00:00'";
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO accounts (id, name, kind, currency_code, '
          'opening_balance, opening_date, sort_order, created_at, updated_at) '
          "VALUES ('banco', 'Banco', 'bank', 'COP', 50000000, '2026-11-01', 0, "
          '$at)',
        )
        ..execute(
          'INSERT INTO transactions (id, type, date, description, created_at, '
          "updated_at) VALUES ('t1', 'expense', '2026-12-01', 'Mercado', $at)",
        )
        ..execute(
          'INSERT INTO entries (id, transaction_id, account_id, amount, '
          "currency_code) VALUES ('e1', 't1', 'banco', -10000000, 'COP')",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 22);

      final tx = await db.select(db.transactionTable).getSingle();
      expect(tx.description, 'Mercado');
      expect(tx.gmfAmount, equals(null));
      final entry = await db.select(db.entryTable).getSingle();
      expect(entry.amount, -10000000);

      await db.close();
    },
  );

  test(
    'v22 → v23: llegan los logros, vacíos y con las celebraciones encendidas '
    '(D109)',
    () async {
      final schema = await verifier.schemaAt(22);
      schema.rawDatabase
        ..execute(
          "INSERT INTO currencies VALUES ('COP','Peso colombiano','\$',2,0)",
        )
        ..execute(
          'INSERT INTO user_profile (id, display_name, main_currency_code, '
          "created_at, updated_at) VALUES (1, 'Ana', 'COP', "
          "'2026-12-20T10:00:00', '2026-12-20T10:00:00')",
        );

      final db = AppDatabase(schema.newConnection());
      await verifier.migrateAndValidate(db, 23);

      final profile = await db.select(db.userProfileTable).getSingle();
      expect(profile.displayName, 'Ana');
      expect(profile.celebrateAchievements, isTrue);
      expect(await db.select(db.achievementTable).get(), isEmpty);

      await db.close();
    },
  );
}

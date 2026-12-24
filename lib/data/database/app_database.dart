import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../domain/accounts/account.dart';
import '../../domain/capture/capture.dart';
import '../../domain/capture/capture_settings.dart';
import '../../domain/capture/parser_template.dart';
import '../../domain/cards/card.dart';
import '../../domain/cards/installment_terms.dart';
import '../../domain/categories/category.dart';
import '../../domain/institutions/account_look.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/loans/loan.dart';
import '../../domain/profile/user_profile.dart';
import '../../domain/recurring/recurring.dart';
import 'app_database.steps.dart';
import 'converters.dart';
import 'tables/achievement_tables.dart';
import 'tables/capture_tables.dart';
import 'tables/card_tables.dart';
import 'tables/currencies_table.dart';
import 'tables/ledger_tables.dart';
import 'tables/loan_tables.dart';
import 'tables/people_tables.dart';
import 'tables/planning_tables.dart';
import 'tables/rate_tables.dart';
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
    CardDetailsTable,
    InstallmentPlanTable,
    InstallmentTable,
    BudgetTable,
    RecurringRuleTable,
    RecurringOccurrenceTable,
    NotificationLogTable,
    DebitCardTable,
    CardPocketMoveTable,
    ImportBatchTable,
    ReconciliationTable,
    PersonTable,
    DebtDetailsTable,
    SharedExpensePartTable,
    AttachmentTable,
    InvoiceTable,
    DetectedTransactionTable,
    ParserTemplateTable,
    KeywordRuleTable,
    MerchantRuleTable,
    RecurringAliasTable,
    CapturePreferencesTable,
    NotificationPreferencesTable,
    ExchangeRateTable,
    InterestRateTable,
    ReferenceRateTable,
    LoanDetailsTable,
    LoanPaymentTable,
    AchievementTable,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.executor);

  /// Base de datos real del dispositivo, en [file] (`finanzas.sqlite` en el
  /// directorio de documentos de la app, ver `AppPaths`).
  factory AppDatabase.open(Future<File> Function() file) => AppDatabase(
    driftDatabase(
      name: 'finanzas',
      native: DriftNativeOptions(
        databasePath: () async => (await file()).path,
        // La captura con la app cerrada (D66) puede coincidir un instante con
        // la app abriéndose: que una espere a la otra en vez de fallar.
        setup: (db) => db.execute('PRAGMA busy_timeout = 5000'),
      ),
    ),
  );

  /// Versión del esquema. Cada cambio de tablas incrementa este número y
  /// agrega un paso de migración; nunca se modifica un esquema publicado.
  ///
  /// v1: monedas y perfil.
  /// v2: cuentas, categorías, operaciones y partidas.
  /// v3: tarjetas de crédito, compras a cuotas y cuotas.
  /// v4: presupuestos, recurrentes, registro de avisos y preferencia de
  ///     notificaciones.
  /// v5: tarjetas débito y medio de pago de cada operación.
  /// v6: lotes de importación (para deshacer una importación).
  /// v7: devoluciones, conciliación, deudas, gastos compartidos,
  ///     comprobantes y planes de cuotas anteriores a la app.
  /// v8: recurrentes esenciales o flexibles (D61).
  /// v9: entidad, color y franquicia de cuentas y tarjetas (D63).
  /// v10: movimientos detectados en SMS y notificaciones (D66).
  /// v11: otras monedas, intereses de las cuotas y tasas guardadas (D67).
  /// v12: compras a cuotas esenciales o flexibles (D68).
  /// v13: préstamos del banco (D68).
  /// v14: SMS con su propio permiso y avisos solo de bancos (D76).
  /// v15: más monedas y tasas de referencia automáticas (D93).
  /// v16: llave Bre-B de las cuentas (D96). v17: avatar de Inicio (D97).
  /// v18: avances de tarjeta (D100). v19: aportes a ahorros (D101).
  /// v20: facturas electrónicas (D102).
  /// v21: recurrentes con tarjeta débito y bolsillo de la tarjeta (D104).
  /// v22: cuatro por mil de cada movimiento (D106).
  /// v23: logros (D109).
  @override
  int get schemaVersion => currentSchemaVersion;

  /// Versión del esquema de esta app (para validar copias sin abrir una
  /// base de datos).
  static const currentSchemaVersion = 23;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      // Todo o nada, y marcando la versión dentro de la misma transacción: si
      // la app se cierra mientras crea la base (la primera vez que se abre),
      // no queda una base a medias, sin perfil, que la dejaría cargando para
      // siempre.
      await transaction(() async {
        await _dropUnfinishedCreation();
        await m.createAll();
        await _seedCurrenciesAndProfile();
        await _seedLedgerDefaults();
        await _seedCapturePreferences();
        await customStatement('PRAGMA user_version = $currentSchemaVersion');
      });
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
      from2To3: (m, schema) async {
        await m.createTable(schema.cardDetails);
        await m.createTable(schema.installmentPlans);
        await m.createTable(schema.installments);
        await m.createIndex(schema.idxInstallmentsPaidBy);
        await _seedCardCategories();
      },
      from3To4: (m, schema) async {
        await m.createTable(schema.budgets);
        await m.createTable(schema.recurringRules);
        await m.createTable(schema.notificationLog);
        await m.addColumn(
          schema.transactions,
          schema.transactions.recurringRuleId,
        );
        await m.addColumn(
          schema.userProfile,
          schema.userProfile.notificationsEnabled,
        );
      },
      from4To5: (m, schema) async {
        await m.createTable(schema.debitCards);
        await m.addColumn(schema.transactions, schema.transactions.debitCardId);
      },
      from5To6: (m, schema) async {
        await m.createTable(schema.importBatches);
        await m.addColumn(
          schema.transactions,
          schema.transactions.importBatchId,
        );
      },
      // Fase 7: devoluciones, conciliación, deudas con personas, gastos
      // compartidos, comprobantes y planes de cuotas anteriores a la app.
      from6To7: (m, schema) async {
        await m.addColumn(schema.transactions, schema.transactions.refundOfId);
        await m.createIndex(schema.idxTransactionsRefundOf);
        await m.createTable(schema.reconciliations);
        await m.createIndex(schema.idxReconciliationsAccount);
        await m.createTable(schema.people);
        await m.createTable(schema.debtDetails);
        await m.createIndex(schema.idxDebtDetailsPerson);
        await m.createTable(schema.sharedExpenseParts);
        await m.createIndex(schema.idxSharedPartsTransaction);
        await m.createTable(schema.attachments);
        await m.createIndex(schema.idxAttachmentsTransaction);
        // D24: transaction_id deja de ser obligatorio. SQLite no cambia la
        // nulabilidad de una columna: se reconstruye la tabla conservando
        // sus filas (las cuotas siguen apuntando al mismo id de plan).
        await m.alterTable(
          TableMigration(
            schema.installmentPlans,
            newColumns: [
              schema.installmentPlans.description,
              schema.installmentPlans.purchaseDate,
              schema.installmentPlans.priorPaidCount,
            ],
          ),
        );
      },
      // D61: recurrentes esenciales o flexibles. Las reglas existentes
      // toman el valor por defecto (esencial).
      from7To8: (m, schema) async {
        await m.addColumn(
          schema.recurringRules,
          schema.recurringRules.priority,
        );
      },
      // D63: entidad, color y franquicia de cada cuenta. Todo o nada, y con
      // la versión dentro de la misma transacción: si la app se cierra a
      // mitad, la próxima vez se repite completa.
      from8To9: (m, schema) => transaction(() async {
        final a = schema.accounts;
        for (final column in [
          a.institutionId,
          a.initials,
          a.colorToken,
          a.networkId,
          a.institutionManual,
          a.colorManual,
        ]) {
          await m.addColumn(a, column);
        }
        await fillMissingLooks();
        await customStatement('PRAGMA user_version = 9');
      }),
      // D66: movimientos detectados. Todo o nada, como la anterior.
      from9To10: (m, schema) => transaction(() async {
        await m.addColumn(schema.accounts, schema.accounts.lastDigits);
        await m.createTable(schema.detectedTransactions);
        await m.createIndex(schema.idxDetectedStatus);
        await m.createTable(schema.parserTemplates);
        await m.createTable(schema.keywordRules);
        await m.createTable(schema.merchantRules);
        await m.createTable(schema.recurringAliases);
        await m.createTable(schema.capturePreferences);
        await m.createTable(schema.notificationPreferences);
        await _seedCapturePreferences();
        await customStatement('PRAGMA user_version = 10');
      }),
      // D67: otras monedas, intereses de las cuotas y tasas guardadas. Lo
      // que ya existía queda igual: en su moneda y con tasa cero.
      from10To11: (m, schema) => transaction(() async {
        final t = schema.transactions;
        for (final column in [
          t.originalAmount,
          t.originalCurrency,
          t.exchangeRate,
        ]) {
          await m.addColumn(t, column);
        }
        final r = schema.recurringRules;
        for (final column in [
          r.originalAmount,
          r.originalCurrency,
          r.exchangeRate,
        ]) {
          await m.addColumn(r, column);
        }
        final p = schema.installmentPlans;
        for (final column in [
          p.interestRate,
          p.interestBasis,
          p.interestFrom,
          p.note,
        ]) {
          await m.addColumn(p, column);
        }
        await m.addColumn(
          schema.installments,
          schema.installments.interestTransactionId,
        );
        await m.createTable(schema.exchangeRates);
        await m.createTable(schema.interestRates);
        await customStatement('PRAGMA user_version = 11');
      }),
      // D68: las cuotas de cada compra, esenciales o flexibles.
      from11To12: (m, schema) => transaction(() async {
        await m.addColumn(
          schema.installmentPlans,
          schema.installmentPlans.priority,
        );
        await customStatement('PRAGMA user_version = 12');
      }),
      // D68: préstamos del banco. Solo tablas nuevas.
      from12To13: (m, schema) => transaction(() async {
        await m.createTable(schema.loanDetails);
        await m.createTable(schema.loanPayments);
        await m.createIndex(schema.idxLoanPaymentsLoan);
        await customStatement('PRAGMA user_version = 13');
      }),
      // D76: los SMS se leen con su propio permiso, y de las notificaciones
      // solo quedan Google Wallet y los bancos. Salen de la lista las apps de
      // mensajes; lo ya detectado no se toca. SQLite no cambia el valor por
      // defecto de una columna: se reconstruye la tabla.
      from13To14: (m, schema) => transaction(() async {
        final old = await customSelect(
          'SELECT packages FROM capture_preferences WHERE id = 1',
        ).getSingleOrNull();
        final banks = {
          for (final app
              in old?.readNullable<String>('packages')?.split(',') ??
                  const <String>[])
            if (ListenedApps.isValid(app) && !ListenedApps.isMessaging(app))
              app,
        };
        final p = schema.capturePreferences;
        await m.alterTable(
          TableMigration(
            p,
            columnTransformer: {
              // Quien los leía por las notificaciones tiene que aceptarlo de
              // nuevo: ahora es otro permiso.
              p.smsEnabled: const CustomExpression<int>('0'),
              p.smsInvitePending: const CustomExpression<int>(
                'is_enabled AND sms_enabled',
              ),
              p.bankApps: Constant(banks.join(',')),
            },
          ),
        );
        await customStatement('PRAGMA user_version = 14');
      }),
      // D93: monedas nuevas del catálogo (las que ya estaban no se tocan),
      // la caché de tasas de referencia y su interruptor.
      from14To15: (m, schema) => transaction(() async {
        await addMissingCurrencies();
        await m.createTable(schema.referenceRates);
        await m.addColumn(
          schema.userProfile,
          schema.userProfile.autoExchangeRates,
        );
        await customStatement('PRAGMA user_version = 15');
      }),
      // D96: llave Bre-B opcional de cada cuenta.
      from15To16: (m, schema) => transaction(() async {
        await m.addColumn(schema.accounts, schema.accounts.paymentKeyType);
        await m.addColumn(schema.accounts, schema.accounts.paymentKey);
        await customStatement('PRAGMA user_version = 16');
      }),
      // D97: cuántas veces el avatar presentó "Movimientos detectados".
      from16To17: (m, schema) => transaction(() async {
        await m.addColumn(
          schema.capturePreferences,
          schema.capturePreferences.homeIntroShows,
        );
        await customStatement('PRAGMA user_version = 17');
      }),
      // D100: la comisión de un avance, ligada a él.
      from17To18: (m, schema) => transaction(() async {
        await m.addColumn(schema.transactions, schema.transactions.feeOfId);
        await customStatement('PRAGMA user_version = 18');
      }),
      from18To19: (m, schema) => transaction(() async {
        await m.addColumn(
          schema.recurringRules,
          schema.recurringRules.isSavings,
        );
        await m.createTable(schema.recurringOccurrences);
        await customStatement('PRAGMA user_version = 19');
      }),
      from19To20: (m, schema) => transaction(() async {
        await m.createTable(schema.invoices);
        await m.createIndex(schema.idxInvoicesCufe);
        await customStatement('PRAGMA user_version = 20');
      }),
      // D104: recurrentes con tarjeta débito y el bolsillo de cada tarjeta.
      from20To21: (m, schema) => transaction(() async {
        await m.addColumn(
          schema.recurringRules,
          schema.recurringRules.debitCardId,
        );
        await m.addColumn(schema.debitCards, schema.debitCards.separateSince);
        await m.createTable(schema.cardPocketMoves);
        await customStatement('PRAGMA user_version = 21');
      }),
      // D106: el cuatro por mil de cada movimiento. Los de antes quedan sin él.
      from21To22: (m, schema) => transaction(() async {
        await m.addColumn(schema.transactions, schema.transactions.gmfAmount);
        await customStatement('PRAGMA user_version = 22');
      }),
      // D109: los logros. Se reconocen al abrir la app, en silencio.
      from22To23: (m, schema) => transaction(() async {
        await m.createTable(schema.achievements);
        await m.addColumn(
          schema.userProfile,
          schema.userProfile.celebrateAchievements,
        );
        await customStatement('PRAGMA user_version = 23');
      }),
    ),
    beforeOpen: (details) async {
      // SQLite no aplica claves foráneas a menos que se active en cada conexión.
      await customStatement('PRAGMA foreign_keys = ON');
      // Lo que se borra se sobrescribe: no queda legible en el archivo.
      await customStatement('PRAGMA secure_delete = ON');
    },
  );

  /// Da entidad, iniciales y color a las cuentas y tarjetas que aún no
  /// tienen (D63). Se puede repetir: no toca las que ya los tienen, ni los
  /// nombres, saldos o el "Banco o entidad" que escribió el usuario.
  Future<void> fillMissingLooks() async {
    // SQL y no las clases generadas: corre en la migración a v9, aunque el
    // esquema actual sea posterior.
    final rows = await customSelect(
      'SELECT id, name, institution, kind FROM accounts '
      'WHERE color_token IS NULL AND kind NOT IN (?, ?)',
      variables: [
        Variable.withString(AccountKind.personPayable.name),
        Variable.withString(AccountKind.personReceivable.name),
      ],
    ).get();
    for (final row in rows) {
      final kind = row.read<String>('kind');
      final look = AccountLook.detected(
        name: row.read<String>('name'),
        institution: row.readNullable<String>('institution'),
        isCash: kind == AccountKind.cash.name,
        isCard: kind == AccountKind.creditCard.name,
      );
      await customStatement(
        'UPDATE accounts SET institution_id = ?, initials = ?, '
        'color_token = ?, network_id = ?, institution_manual = ? '
        'WHERE id = ?',
        [
          look.institutionId,
          look.initials,
          look.color?.name,
          look.network?.name,
          look.institutionManual ? 1 : 0,
          row.read<String>('id'),
        ],
      );
    }
  }

  /// Borra lo que haya dejado una creación interrumpida antes de este
  /// arreglo. Es seguro: `onCreate` solo corre con la versión en 0, y una
  /// base así nunca llegó a abrirse ni a guardar datos del usuario.
  Future<void> _dropUnfinishedCreation() async {
    final leftovers = await customSelect(
      'SELECT type, name FROM sqlite_master '
      "WHERE type IN ('table', 'view', 'trigger') "
      "AND name NOT LIKE 'sqlite_%'",
    ).get();
    for (final row in leftovers) {
      final type = row.read<String>('type').toUpperCase();
      await customStatement(
        'DROP $type IF EXISTS "${row.read<String>('name')}"',
      );
    }
  }

  /// Agrega las monedas del catálogo que falten. Se puede repetir: no
  /// cambia las que ya existen. SQL y no las clases generadas: corre en la
  /// migración a v15 aunque el esquema actual sea posterior.
  Future<void> addMissingCurrencies() async {
    for (final c in Currencies.all) {
      await customStatement(
        'INSERT OR IGNORE INTO currencies '
        '(code, name, symbol, minor_units, display_decimals) '
        'VALUES (?, ?, ?, ?, ?)',
        [c.code, c.name, c.symbol, c.minorUnits, c.displayDecimals],
      );
    }
  }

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

  /// Ajustes de captura y de notificaciones con sus valores de fábrica: la
  /// captura empieza apagada.
  Future<void> _seedCapturePreferences() async {
    for (final table in ['capture_preferences', 'notification_preferences']) {
      await customStatement('INSERT INTO $table (id) VALUES (1)');
    }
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

  /// Categorías de cargos de tarjeta para bases creadas antes de v3. Si el
  /// usuario ya tenía una categoría con ese nombre, se conserva la suya.
  Future<void> _seedCardCategories() async {
    final emojis = Map.fromEntries(
      DefaultCategories.expense.map((e) => MapEntry(e.$1, e.$2)),
    );
    for (final name in [
      DefaultCategories.cardFee,
      DefaultCategories.interest,
    ]) {
      await customStatement(
        'INSERT OR IGNORE INTO categories (id, name, kind, emoji, sort_order) '
        'SELECT ?, ?, ?, ?, COALESCE(MAX(sort_order), 0) + 1 FROM categories',
        [newId(), name, CategoryKind.expense.name, emojis[name]],
      );
    }
  }
}

/// Cierra la base de datos una sola vez: las llamadas siguientes esperan al
/// mismo cierre (al restaurar una copia, el provider la cierra al
/// descartarse y la restauración espera a que termine). No falla si ya
/// estaba cerrada.
///
/// Primero cierra la conexión, que es lo que libera el archivo. Cerrar las
/// consultas en vivo puede quedarse esperando a suscripciones que Riverpod
/// pausó porque ninguna pantalla las mira; eso se hace después, sin
/// esperarlo.
Future<void> closeQuietly(AppDatabase db) => _closing[db] ??= () async {
  try {
    await db.executor.close();
  } on Object {
    // Ya cerrada.
  }
  unawaited(db.close().then<void>((_) {}, onError: (Object _) {}));
}();

final _closing = Expando<Future<void>>();

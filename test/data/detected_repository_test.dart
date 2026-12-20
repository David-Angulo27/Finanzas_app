import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:drift/native.dart';
import 'package:finanzas_app/app/background_capture.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_detected_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_pipeline.dart';
import 'package:finanzas_app/domain/capture/capture_settings.dart';
import 'package:finanzas_app/domain/capture/merchant_catalog.dart';
import 'package:finanzas_app/domain/capture/parser_template.dart';
import 'package:finanzas_app/domain/capture/recurring_matcher.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftDetectedRepository detected;
  late DriftAccountRepository accounts;
  late String bank;
  late String food;
  final now = DateTime(2026, 12, 9, 20, 16);
  final pipeline = CapturePipeline(
    templates: TemplateSet.parse(
      File('assets/capture/plantillas.json').readAsStringSync(),
      origin: TemplateOrigin.base,
    ),
  );

  ExtractedTransaction extract(
    String text, {
    int minute = 0,
    CaptureSource source = CaptureSource.sms,
  }) => (pipeline.read(
    RawCapture(
      source: source,
      text: text,
      receivedAt: now.add(Duration(minutes: minute)),
      sender: '85540',
    ),
  ) as CaptureExtracted).transaction;

  const purchase =
      r'Banco: Compraste $45.900 en RAPPI con tu T.Cred *1234 el 09/12/2026 '
      '20:15.';
  const unclear =
      r'Banco Xyz informa pago por $80.000. Saldo $1.234.567. Cta 98765432101';

  Future<String> put(ExtractedTransaction e) async =>
      (await detected.add(e)).id;

  ExpenseDraft expense(int amount) => ExpenseDraft(
    date: LocalDate(2026, 12, 9),
    amount: Money.major(amount, 'COP'),
    accountId: bank,
    categoryId: food,
  );

  Future<Money> balance() async => (await accounts.watchBalances().first)
      .firstWhere((b) => b.account.id == bank)
      .balance;

  Future<int> transactions() async =>
      (await db.select(db.transactionTable).get()).length;

  setUp(() async {
    db = createTestDatabase();
    detected = DriftDetectedRepository(db, DriftLedgerRepository(db));
    accounts = DriftAccountRepository(db);
    bank = await accounts.create(
      AccountInput(
        name: 'Ahorros',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: Money.major(1000000, 'COP'),
        openingDate: LocalDate(2026, 1, 1),
        lastDigits: '5678',
      ),
    );
    food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
  });
  tearDown(() => db.close());

  test('un pendiente no altera ningún saldo ni registra movimientos', () async {
    final before = await accounts.watchBalances().first;
    final id = await put(extract(purchase));
    await put(extract(unclear));
    await detected.discard(id, now);
    await detected.restore(id);

    final after = await accounts.watchBalances().first;
    expect(
      [for (final b in after) (b.account.id, b.balance)],
      [for (final b in before) (b.account.id, b.balance)],
    );
    for (final table in ['transactions', 'entries']) {
      final n = await db.customSelect('SELECT COUNT(*) AS n FROM $table').get();
      expect(n.single.read<int>('n'), 0, reason: table);
    }
  });

  test(
    'confirmar registra una sola vez y solo entonces cambia el saldo',
    () async {
      final id = await put(extract(unclear));
      expect(await balance(), Money.major(1000000, 'COP'));

      final transactionId = await detected.confirm(id, expense(80000), now);
      expect(await balance(), Money.major(920000, 'COP'));
      expect(await detected.watchPending().first, isEmpty);
      final row = await db.select(db.detectedTransactionTable).getSingle();
      expect(row.status, DetectedStatus.confirmed);
      expect(row.transactionId, transactionId);
      expect(row.maskedSnippet, null, reason: 'el fragmento ya no hace falta');

      // Un segundo toque, o uno desde una notificación, no lo repite.
      await expectLater(
        detected.confirm(id, expense(80000), now),
        throwsA(isA<DomainException>()),
      );
      expect(await transactions(), 1);
    },
  );

  test('si el registro falla, el movimiento sigue en la bandeja', () async {
    final id = await put(extract(purchase));
    final wrong = ExpenseDraft(
      date: LocalDate(2026, 12, 9),
      amount: Money.major(10, 'USD'),
      accountId: bank,
      categoryId: food,
    );
    await expectLater(detected.confirm(id, wrong, now), throwsA(anything));
    expect((await detected.watchPending().first).single.id, id);

    // Al confirmar varios, un fallo los deja todos sin registrar.
    final ok = await put(extract(purchase, minute: 1));
    await expectLater(
      detected.confirmAll({ok: expense(100), id: wrong}, now),
      throwsA(anything),
    );
    expect(await detected.watchPending().first, hasLength(2));
    expect(await transactions(), 0);
    expect(await balance(), Money.major(1000000, 'COP'));

    await detected.confirmAll({ok: expense(100), id: expense(200)}, now);
    expect(await transactions(), 2);
  });

  test('el mismo pago por dos fuentes se une y se completa', () async {
    final first = await detected.add(
      extract('Rappi\n\$45.900', source: CaptureSource.googleWallet),
    );
    expect(first.isNew, isTrue);
    final second = await detected.add(extract(purchase, minute: 1));
    expect(second, (id: first.id, isNew: false));
    final t = (await detected.watchPending().first).single;
    expect(t.sources, {CaptureSource.googleWallet, CaptureSource.sms});
    expect(t.merchant, 'Rappi');
    expect(t.last4, '1234', reason: 'lo que faltaba');
    expect(t.confidence, CaptureConfidence.high);

    // El mismo mensaje otra vez (la app de mensajes lo vuelve a mostrar).
    final again = await detected.add(extract(purchase, minute: 1));
    expect(again.isNew, isFalse);
    expect(await detected.watchPending().first, hasLength(1));
  });

  test('dos compras iguales seguidas, por la misma fuente, son dos', () async {
    const plain = r'Banco: Compraste $45.900 en RAPPI con tu T.Cred *1234.';
    final first = await detected.add(extract(plain));
    final second = await detected.add(extract(plain, minute: 1));
    expect((first.isNew, second.isNew), (true, true));

    // Los avisos de Google Wallet de las dos: uno para cada una.
    const wallet = 'Rappi\n\$45.900 con Visa ••1234';
    for (final minute in [0, 1]) {
      final added = await detected.add(
        extract(wallet, minute: minute, source: CaptureSource.googleWallet),
      );
      expect(added.isNew, isFalse);
    }
    final pending = await detected.watchPending().first;
    expect(pending, hasLength(2));
    for (final t in pending) {
      expect(t.sources, {CaptureSource.sms, CaptureSource.googleWallet});
    }
  });

  test('el segundo aviso no revive lo confirmado ni lo descartado', () async {
    final id = await put(extract(purchase));
    await detected.confirm(id, expense(45900), now);
    final late = await detected.add(
      extract('Rappi\n\$45.900', source: CaptureSource.googleWallet),
    );
    expect(late, (id: id, isNew: false));
    expect(await detected.watchPending().first, isEmpty);
    expect(await transactions(), 1);
    expect(await detected.watchRecordedIds().first, hasLength(1));
  });

  test('qué apps se escuchan', () async {
    final settings = DriftCaptureSettingsRepository(db);
    Future<CapturePreferences> prefs() => settings.watchPreferences().first;
    // Apagada, ninguna.
    expect((await prefs()).listenedWallet, isEmpty);
    expect((await prefs()).listenedBanks, isEmpty);
    expect((await prefs()).accepts(CaptureSource.sms), isFalse);
    expect((await prefs()).accepts(CaptureSource.manual), isTrue);

    await settings.setEnabled(enabled: true);
    expect((await prefs()).listenedWallet, {ListenedApps.wallet});
    // Los SMS y las apps de bancos, solo si el usuario los activa.
    expect((await prefs()).readsSms, isFalse);
    expect((await prefs()).accepts(CaptureSource.bankApp), isFalse);
    await settings.setSmsEnabled(enabled: true);
    expect((await prefs()).accepts(CaptureSource.sms), isTrue);

    await settings.setBankApps({'com.nequi.MobileApp'});
    expect((await prefs()).listenedBanks, {'com.nequi.MobileApp'});
    expect((await prefs()).accepts(CaptureSource.bankApp), isTrue);
    for (final bad in [
      'nequi', 'com.a,com.b', 'com..x', '*', //
      // Las de mensajes, nunca.
      'com.google.android.apps.messaging', 'com.samsung.android.messaging',
      'com.android.mms', 'com.whatsapp', 'org.telegram.messenger',
    ]) {
      expect(
        () => settings.setBankApps({bad}),
        throwsA(isA<DomainException>()),
        reason: bad,
      );
    }
    expect((await prefs()).listenedBanks, {'com.nequi.MobileApp'});
    await settings.setBankApps({});
    expect((await prefs()).readsNotifications, isTrue);
    await settings.setWalletEnabled(enabled: false);
    expect((await prefs()).readsNotifications, isFalse);
    expect((await prefs()).accepts(CaptureSource.googleWallet), isFalse);
  });

  test('con la app cerrada solo se usa una base lista', () async {
    final dir = Directory.systemTemp.createTempSync('captura');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/finanzas.sqlite');
    expect(await isDatabaseReady(file), isFalse);
    final real = AppDatabase(NativeDatabase(file));
    await real.customSelect('SELECT 1').get();
    await real.close();
    expect(await isDatabaseReady(file), isTrue);

    // Una versión anterior: la actualiza la app, no el lector.
    final old = sqlite3.open(file.path)..userVersion = 9;
    old.close();
    expect(await isDatabaseReady(file), isFalse);
  });

  test('los 4 dígitos se guardan, se cambian y se quitan', () async {
    Future<String?> digits() async => (await accounts.watchBalances().first)
        .firstWhere((b) => b.account.id == bank)
        .account
        .lastDigits;
    AccountInput input(String? digits) => AccountInput(
      name: 'Ahorros',
      kind: AccountKind.savings,
      currencyCode: 'COP',
      openingBalance: Money.major(1000000, 'COP'),
      openingDate: LocalDate(2026, 1, 1),
      lastDigits: digits,
    );
    expect(await digits(), '5678');
    await accounts.update(bank, input('4321'));
    expect(await digits(), '4321');
    await expectLater(
      accounts.update(bank, input('4111111111111111')),
      throwsA(isA<DomainException>()),
    );
    await accounts.update(bank, input(''));
    expect(await digits(), null);
  });

  test('recordar un comercio reemplaza lo que tenía', () async {
    final settings = DriftCaptureSettingsRepository(db);
    await settings.saveMerchantRule(
      MerchantRule(merchantKey: 'rappi', name: 'RAPPI', categoryId: food),
    );
    await settings.saveMerchantRule(
      MerchantRule(merchantKey: 'rappi', name: 'Rappi', accountId: bank),
    );
    final rule = (await settings.watchMerchantRules().first).single;
    expect((rule.name, rule.categoryId, rule.accountId), ('Rappi', null, bank));
    await settings.deleteMerchantRule('rappi');
    expect(await settings.watchMerchantRules().first, isEmpty);
  });

  test(
    'la bandeja recuerda solo la primera vez que se vio y se abrió',
    () async {
      final settings = DriftCaptureSettingsRepository(db);
      final later = now.add(const Duration(days: 3));
      await settings.markInboxSeen(now);
      await settings.markInboxSeen(later);
      await settings.markInboxOpened(later);
      final prefs = await settings.watchPreferences().first;
      expect(prefs.inboxFirstSeenAt?.toLocal(), now);
      expect(prefs.inboxOpenedAt?.toLocal(), later);
    },
  );

  test('guarda los campos leídos, con las horas del teléfono', () async {
    await put(extract(purchase));
    final t = (await detected.watchPending().first).single;
    expect(t.amount, Money.major(45900, 'COP'));
    expect(t.merchant, 'RAPPI');
    expect(t.last4, '1234');
    expect(t.sources, {CaptureSource.sms});
    expect(t.status, DetectedStatus.pending);
    expect(t.occurredAt, DateTime(2026, 12, 9, 20, 15));
    expect(t.receivedAt, now);
    expect(t.maskedSnippet, null);
    expect(t.dismissedRuleIds, isEmpty);
  });

  test('el texto original no queda en ninguna tabla', () async {
    for (final text in [purchase, unclear]) {
      await put(extract(text));
    }
    final tables = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    for (final table in tables) {
      final name = table.read<String>('name');
      for (final row in await db.customSelect('SELECT * FROM "$name"').get()) {
        final stored = row.data.values.join('|');
        for (final secret in [
          purchase,
          unclear,
          '1.234.567',
          '98765432101',
          'Compraste',
        ]) {
          expect(stored, isNot(contains(secret)), reason: name);
        }
      }
    }
  });

  test('se descarta, se restaura y a los 30 días se borra', () async {
    final id = await put(extract(unclear));
    await detected.discard(id, now);
    expect(await detected.watchPending().first, isEmpty);
    final gone = (await detected.watchDiscarded().first).single;
    expect(gone.maskedSnippet, null, reason: 'el fragmento ya no hace falta');
    await expectLater(
      detected.discard(id, now),
      throwsA(isA<DomainException>()),
    );

    await detected.restore(id);
    expect((await detected.watchPending().first).single.id, id);

    await detected.discard(id, now);
    expect(await detected.purgeDiscarded(now.add(const Duration(days: 29))), 0);
    expect(await detected.purgeDiscarded(now.add(const Duration(days: 31))), 1);
    expect(await detected.watchDiscarded().first, isEmpty);
  });

  test('borrar lo no confirmado conserva lo confirmado', () async {
    final kept = await put(extract(purchase));
    await put(extract(unclear));
    final discarded = await put(extract(unclear, minute: 1));
    await detected.discard(discarded, now);
    await db.customStatement(
      "UPDATE detected_transactions SET status = 'confirmed' WHERE id = ?",
      [kept],
    );
    expect(await detected.deleteUnconfirmed(), 2);
    final rows = await db.select(db.detectedTransactionTable).get();
    expect(rows.single.id, kept);
  });

  group('vinculado a un recurrente', () {
    late DriftRecurringRepository recurring;
    late String rule;

    setUp(() async {
      recurring = DriftRecurringRepository(db, DriftLedgerRepository(db));
      rule = await recurring.create(
        RecurringInput(
          type: TransactionType.expense,
          amount: Money.major(40000, 'COP'),
          accountId: bank,
          categoryId: food,
          description: 'Mercado',
          frequency: RecurrenceFrequency.monthly,
          startDate: LocalDate(2026, 12, 10),
        ),
      );
    });

    Future<String> link(String id, {int day = 10, String? account}) =>
        detected.linkToRecurring(
          id,
          ruleId: rule,
          occurrence: LocalDate(2026, 12, day),
          amount: Money.major(45900, 'COP'),
          date: LocalDate(2026, 12, 9),
          now: now,
          accountId: account,
        );

    Future<LocalDate> next() async =>
        (await recurring.watchRules().first).single.nextDate;

    test('registra uno solo y el recurrente queda pagado', () async {
      final id = await put(extract(purchase));
      final txId = await link(id);
      expect(await transactions(), 1);
      expect(await balance(), Money.major(954100, 'COP'));
      expect(await next(), LocalDate(2027, 1, 10));
      final row = await db.select(db.detectedTransactionTable).getSingle();
      expect(row.status, DetectedStatus.linkedToRecurring);
      expect((row.transactionId, row.recurringRuleId), (txId, rule));
      expect(row.recurringOccurrence, LocalDate(2026, 12, 10));
      expect(await detected.watchPending().first, isEmpty);

      // Ni tocando dos veces ni con otro aviso del mismo cobro se repite.
      await expectLater(link(id), throwsA(isA<DomainException>()));
      final other = await put(extract(purchase, minute: 30));
      await expectLater(link(other), throwsA(isA<DomainException>()));
      expect(await transactions(), 1);
      // El segundo sigue en la bandeja, sin quedar a medias.
      expect((await detected.watchPending().first).single.id, other);
    });

    test('si ya se confirmó a mano, no se registra otra vez', () async {
      final id = await put(extract(purchase));
      await recurring.confirm(rule, LocalDate(2026, 12, 10));
      await expectLater(link(id), throwsA(isA<DomainException>()));
      expect(await transactions(), 1);
      expect(await next(), LocalDate(2027, 1, 10));
      expect((await detected.watchPending().first).single.id, id);
    });

    test('sale de la cuenta que dice el mensaje', () async {
      final card = await accounts.create(
        AccountInput(
          name: 'Nequi',
          kind: AccountKind.wallet,
          currencyCode: 'COP',
          openingBalance: Money.major(100000, 'COP'),
          openingDate: LocalDate(2026, 1, 1),
        ),
      );
      await link(await put(extract(purchase)), account: card);
      expect(await balance(), Money.major(1000000, 'COP'));
      final other = (await accounts.watchBalances().first).firstWhere(
        (b) => b.account.id == card,
      );
      expect(other.balance, Money.major(54100, 'COP'));
    });

    test('"No, es otro" se recuerda', () async {
      final id = await put(extract(purchase));
      await detected.dismissRecurring(id, {rule});
      await detected.dismissRecurring(id, {'otro'});
      final t = (await detected.watchPending().first).single;
      expect(t.dismissedRuleIds, {rule, 'otro'});
    });

    test('los otros nombres se borran con el recurrente', () async {
      final settings = DriftCaptureSettingsRepository(db);
      await settings.saveRecurringAlias(rule, 'MERCADO*XYZ S.A.S');
      await settings.saveRecurringAlias(rule, 'Mercado');
      await settings.saveRecurringAlias(rule, 'mercado');
      expect(await settings.watchRecurringAliases().first, {
        rule: {'mercado'},
      });
      await expectLater(
        settings.saveRecurringAlias(rule, '  '),
        throwsA(isA<DomainException>()),
      );
      await recurring.delete(rule);
      expect(await settings.watchRecurringAliases().first, isEmpty);
    });

    test('cuánto puede variar el cobro', () async {
      final settings = DriftCaptureSettingsRepository(db);
      var t = (await settings.watchPreferences().first).tolerance;
      expect((t.percent, t.days), (5, 5));
      await settings.setTolerance(
        const RecurringTolerance(percent: 10, days: 3),
      );
      t = (await settings.watchPreferences().first).tolerance;
      expect((t.percent, t.days), (10, 3));
    });
  });

  group('Enseñar formato', () {
    ParserTemplate template(String id, {required TemplateOrigin origin}) =>
        ParserTemplate.fromJson({
          'id': id,
          'issuer': 'Banco Azul',
          'type': 'expense',
          'version': 1,
          'pattern': 'compra {amount} en {merchant}{end}',
        }, origin: origin);

    test('completa el pendiente sin tocar ningún saldo', () async {
      final id = await put(extract(unclear));
      final before = (await detected.watchPending().first).single;
      expect(before.confidence, CaptureConfidence.low);
      expect(before.maskedSnippet, isNotNull);

      await detected.improve(id, (
        type: DetectedType.expense,
        amount: null,
        merchant: 'RAPPI',
        last4: null,
        layer: ExtractionLayer.deviceAi,
        templateId: null,
      ));
      var t = (await detected.watchPending().first).single;
      // Lo que no se leyó de nuevo se deja como estaba.
      expect(t.amount, Money.major(80000, 'COP'));
      expect(t.merchantKey, 'rappi');
      expect(t.confidence, CaptureConfidence.medium);
      expect(t.maskedSnippet, isNull);

      await detected.improve(id, (
        type: DetectedType.expense,
        amount: Money.major(81000, 'COP'),
        merchant: 'RAPPI',
        last4: '5678',
        layer: ExtractionLayer.learned,
        templateId: 'propia-1',
      ));
      t = (await detected.watchPending().first).single;
      expect(t.amount, Money.major(81000, 'COP'));
      expect(t.confidence, CaptureConfidence.high);
      expect(await detected.countByLayer(), {ExtractionLayer.learned: 1});
      expect(await balance(), Money.major(1000000, 'COP'));
      expect(await transactions(), 0);
    });

    test('lo ya revisado no cambia', () async {
      final id = await put(extract(unclear));
      await detected.confirm(id, expense(80000), now);
      await detected.improve(id, (
        type: DetectedType.income,
        amount: Money.major(1, 'COP'),
        merchant: 'X',
        last4: null,
        layer: ExtractionLayer.deviceAi,
        templateId: null,
      ));
      final row = await db.select(db.detectedTransactionTable).getSingle();
      expect((row.type, row.amount), (DetectedType.expense, 8000000));
    });

    test('se guardan, se olvidan y conviven con los descargados', () async {
      final settings = DriftCaptureSettingsRepository(db);
      await settings.saveLearnedTemplate(
        template('propia-1', origin: TemplateOrigin.learned),
      );
      expect(await settings.downloadedAt(), isNull);
      await settings.replaceDownloaded([
        template('a', origin: TemplateOrigin.remote),
        template('b', origin: TemplateOrigin.remote),
      ]);
      await settings.replaceDownloaded([
        template('b', origin: TemplateOrigin.remote),
      ]);
      expect(await settings.downloadedAt(), isNotNull);
      Future<Set<String>> ids() async => {
        for (final t in await settings.watchTemplates().first)
          '${t.origin.name} ${t.id}',
      };
      expect(await ids(), {'learned propia-1', 'remote b'});
      await settings.deleteLearnedTemplate('b');
      await settings.deleteLearnedTemplate('propia-1');
      expect(await ids(), {'remote b'});
    });

    test('uno dañado no estorba a los demás', () async {
      final settings = DriftCaptureSettingsRepository(db);
      await settings.saveLearnedTemplate(
        template('propia-1', origin: TemplateOrigin.learned),
      );
      for (final bad in ['{', '{"id":"x"}', '[]']) {
        await db.customInsert(
          'INSERT OR REPLACE INTO parser_templates '
          "(id, issuer, origin, version, definition) VALUES ('x', 'X', "
          "'remote', 1, ?)",
          variables: [Variable.withString(bad)],
        );
        expect(
          [for (final t in await settings.watchTemplates().first) t.id],
          ['propia-1'],
        );
      }
    });
  });

  test('la captura empieza apagada y solo caben 4 dígitos', () async {
    final prefs = await db.select(db.capturePreferencesTable).getSingle();
    expect(prefs.isEnabled, isFalse);
    expect(prefs.smsEnabled, isFalse);
    expect(prefs.smsInvitePending, isFalse);
    final notify = await db.select(db.notificationPreferencesTable).getSingle();
    expect((notify.backupWeekday, notify.backupMinute), (7, 19 * 60));

    Future<int> setDigits(String digits) => db.customUpdate(
      'UPDATE accounts SET last_digits = ?',
      variables: [Variable.withString(digits)],
    );
    await setDigits('1234');
    for (final bad in ['4111111111111234', '123', '12a4']) {
      await expectLater(setDigits(bad), throwsA(anything), reason: bad);
    }
  });
}

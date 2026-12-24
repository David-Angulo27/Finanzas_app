import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debit_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

/// Recurrentes cobrados con tarjeta débito y el bolsillo de la tarjeta
/// (D104), con la base de datos real.
Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 12, 23);
final throwsDomain = throwsA(isA<DomainException>());

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftDebitCardRepository cards;
  late DriftLedgerRepository ledger;
  late DriftRecurringRepository recurring;
  late String bank;
  late String nequi;
  late String card;
  late String food;

  Future<Money> balanceOf(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  ExpenseDraft spend(int pesos, {String? cardId}) => ExpenseDraft(
    date: today,
    amount: cop(pesos),
    accountId: bank,
    categoryId: food,
    debitCardId: cardId,
  );

  RecurringInput rule({String? cardId, String? account, bool auto = false}) =>
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(45000),
        accountId: account ?? bank,
        categoryId: food,
        description: 'Netflix',
        frequency: RecurrenceFrequency.monthly,
        startDate: today,
        isAutomatic: auto,
        debitCardId: cardId,
      );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    cards = DriftDebitCardRepository(db);
    ledger = DriftLedgerRepository(db);
    recurring = DriftRecurringRepository(db, ledger);
    Future<String> account(String name, AccountKind kind, int opening) =>
        accounts.create(
          AccountInput(
            name: name,
            kind: kind,
            currencyCode: 'COP',
            openingBalance: cop(opening),
            openingDate: LocalDate(2026, 1, 1),
          ),
        );
    bank = await account('Bancolombia', AccountKind.savings, 500000);
    nequi = await account('Nequi', AccountKind.wallet, 80000);
    card = await cards.create(
      DebitCardInput(accountId: bank, name: 'Débito', lastDigits: '1234'),
    );
    food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
  });
  tearDown(() => db.close());

  group('Bolsillo de la tarjeta', () {
    test('por defecto todo es disponible: nada cambia', () async {
      await ledger.record(spend(20000, cardId: card));
      final split = await cards.watchSplit(bank).first;
      expect(split.hasPockets, isFalse);
      expect(split.available, cop(480000));
      expect((await cards.watchAll().first).single.isSeparate, isFalse);
    });

    test(
      'pasar a la tarjeta y pagar con ella: el saldo no cambia de más',
      () async {
        await cards.setSeparate(card, separate: true);
        await cards.movePocket(card, cop(100000), toCard: true);
        // Pasar dinero no es un movimiento: el saldo sigue igual.
        expect(await balanceOf(bank), cop(500000));
        expect(await ledger.watchTransactions().first, isEmpty);

        await ledger.record(spend(30000, cardId: card));
        expect(await balanceOf(bank), cop(470000));
        final split = await cards.watchSplit(bank).first;
        expect(split.pocketOf(card), cop(70000));
        expect(split.available, cop(400000));
        expect(split.available + split.pocketOf(card), cop(470000));
      },
    );

    test(
      'no se pasa más de lo disponible ni se devuelve más del bolsillo',
      () async {
        await cards.setSeparate(card, separate: true);
        await expectLater(
          cards.movePocket(card, cop(500001), toCard: true),
          throwsDomain,
        );
        await cards.movePocket(card, cop(50000), toCard: true);
        await expectLater(
          cards.movePocket(card, cop(50001), toCard: false),
          throwsDomain,
        );
        await cards.movePocket(card, cop(20000), toCard: false);
        expect((await cards.watchSplit(bank).first).pocketOf(card), cop(30000));
      },
    );

    test('una tarjeta que no se maneja aparte no recibe dinero', () async {
      await expectLater(
        cards.movePocket(card, cop(1000), toCard: true),
        throwsDomain,
      );
    });

    test('unificarla devuelve su bolsillo a lo disponible', () async {
      await cards.setSeparate(card, separate: true);
      await cards.movePocket(card, cop(100000), toCard: true);
      await cards.setSeparate(card, separate: false);
      final split = await cards.watchSplit(bank).first;
      expect(split.hasPockets, isFalse);
      expect(split.available, cop(500000));
    });

    test(
      'archivarla devuelve su bolsillo y sus recurrentes a la cuenta',
      () async {
        await cards.setSeparate(card, separate: true);
        await cards.movePocket(card, cop(100000), toCard: true);
        final ruleId = await recurring.create(rule(cardId: card), today: today);

        await cards.setArchived(card, archived: true);

        final archived = (await cards.watchAll().first).single;
        expect(archived.isArchived, isTrue);
        expect(archived.separateSince, isNull);
        expect((await cards.watchSplit(bank).first).available, cop(500000));
        final saved = (await recurring.watchRules().first).single;
        expect(saved.id, ruleId);
        expect(saved.debitCardId, isNull);
        // Se sigue pudiendo registrar, desde la cuenta.
        await recurring.confirm(ruleId, today);
        expect(await balanceOf(bank), cop(455000));
      },
    );

    test(
      'con bolsillo o recurrentes, se archiva en vez de eliminarse',
      () async {
        await cards.setSeparate(card, separate: true);
        await cards.movePocket(card, cop(1000), toCard: true);
        await expectLater(cards.deleteIfUnused(card), throwsDomain);

        final other = await cards.create(
          DebitCardInput(accountId: bank, name: 'Otra'),
        );
        await recurring.create(rule(cardId: other), today: today);
        await expectLater(cards.deleteIfUnused(other), throwsDomain);
      },
    );

    test('el saldo general no cambia: Cuentas suma igual', () async {
      final before = (await accounts.watchBalances().first).fold(
        0,
        (a, b) => a + b.balance.minor,
      );
      await cards.setSeparate(card, separate: true);
      await cards.movePocket(card, cop(200000), toCard: true);
      final after = (await accounts.watchBalances().first).fold(
        0,
        (a, b) => a + b.balance.minor,
      );
      expect(after, before);
    });
  });

  group('Recurrentes con tarjeta débito', () {
    test('se guarda y se ve con el nombre de la tarjeta', () async {
      await recurring.create(rule(cardId: card), today: today);
      final saved = (await recurring.watchRules().first).single;
      expect(saved.debitCardId, card);
      expect(saved.debitCardLabel, 'Débito ••1234');
      expect(saved.accountId, bank);
    });

    test('al confirmarlo, el gasto sale una vez de la cuenta y lleva la '
        'tarjeta', () async {
      final id = await recurring.create(rule(cardId: card), today: today);
      final txId = await recurring.confirm(id, today);
      final txs = await ledger.watchTransactions().first;
      expect(txs, hasLength(1));
      expect(txs.single.id, txId);
      expect(txs.single.debitCardId, card);
      expect(await balanceOf(bank), cop(455000));
      // La misma fecha no se confirma dos veces.
      await expectLater(recurring.confirm(id, today), throwsDomain);
      expect(await ledger.watchTransactions().first, hasLength(1));
    });

    test(
      'el automático también lleva la tarjeta y sale de su bolsillo',
      () async {
        await cards.setSeparate(card, separate: true);
        await cards.movePocket(card, cop(100000), toCard: true);
        await recurring.create(rule(cardId: card, auto: true), today: today);
        expect(await recurring.generateAutomatic(today), 1);
        final tx = (await ledger.watchTransactions().first).single;
        expect(tx.debitCardId, card);
        expect(await balanceOf(bank), cop(455000));
        expect((await cards.watchSplit(bank).first).pocketOf(card), cop(55000));
      },
    );

    test('si esta vez se paga con otra cuenta, no usa la tarjeta', () async {
      final id = await recurring.create(rule(cardId: card), today: today);
      await recurring.confirm(id, today, accountId: nequi);
      final tx = (await ledger.watchTransactions().first).single;
      expect(tx.debitCardId, isNull);
      expect(await balanceOf(nequi), cop(35000));
      expect(await balanceOf(bank), cop(500000));
    });

    test('la tarjeta debe ser de la cuenta que paga', () async {
      await expectLater(
        recurring.create(
          rule(cardId: card, account: nequi),
          today: today,
        ),
        throwsDomain,
      );
    });

    test('se puede quitar la tarjeta al editarlo', () async {
      final id = await recurring.create(rule(cardId: card), today: today);
      await recurring.update(id, rule(), today: today);
      expect((await recurring.watchRules().first).single.debitCardId, isNull);
    });

    test('los recurrentes de antes siguen igual, sin tarjeta', () async {
      final id = await recurring.create(rule(), today: today);
      await recurring.confirm(id, today);
      final tx = (await ledger.watchTransactions().first).single;
      expect(tx.debitCardId, isNull);
      expect(await balanceOf(bank), cop(455000));
    });
  });
}

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debit_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);
final throwsDomain = throwsA(isA<DomainException>());

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftDebitCardRepository cards;
  late DriftLedgerRepository ledger;

  late String cash;
  late String bancolombia;
  late String davivienda;
  late String nequi;
  late String food;

  Future<String> createAccount(String name, AccountKind kind, int opening) =>
      accounts.create(
        AccountInput(
          name: name,
          kind: kind,
          currencyCode: 'COP',
          openingBalance: cop(opening),
          openingDate: LocalDate(2026, 1, 1),
        ),
      );

  ExpenseDraft lunch({String? account, String? card, int amount = 50000}) =>
      ExpenseDraft(
        date: today,
        amount: cop(amount),
        accountId: account ?? bancolombia,
        categoryId: food,
        description: 'Almuerzo',
        debitCardId: card,
      );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    cards = DriftDebitCardRepository(db);
    ledger = DriftLedgerRepository(db);
    cash = (await accounts.watchBalances().first).single.account.id;
    bancolombia = await createAccount(
      'Bancolombia',
      AccountKind.savings,
      1000000,
    );
    davivienda = await createAccount('Davivienda', AccountKind.bank, 500000);
    nequi = await createAccount('Nequi', AccountKind.wallet, 80000);
    food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
  });
  tearDown(() => db.close());

  test('tarjetas de varios bancos, cada una vinculada a su cuenta', () async {
    final b = await cards.create(
      DebitCardInput(
        accountId: bancolombia,
        name: 'Débito Bancolombia',
        lastDigits: '1234',
      ),
    );
    await cards.create(
      DebitCardInput(accountId: davivienda, name: 'Débito Davivienda'),
    );
    await cards.create(DebitCardInput(accountId: nequi, name: 'Tarjeta Nequi'));

    final all = await cards.watchAll().first;
    expect(all, hasLength(3));
    final first = all.firstWhere((c) => c.id == b);
    expect(first.accountId, bancolombia);
    expect(first.label, 'Débito Bancolombia ••1234');
  });

  test('no se vincula a efectivo ni se guarda el número completo', () async {
    await expectLater(
      cards.create(DebitCardInput(accountId: cash, name: 'Débito')),
      throwsDomain,
    );
    await expectLater(
      cards.create(
        DebitCardInput(
          accountId: bancolombia,
          name: 'Débito',
          lastDigits: '4111111111111111',
        ),
      ),
      throwsDomain,
    );
    expect(await cards.watchAll().first, isEmpty);
  });

  test('pagar con débito descuenta de su cuenta y queda en el movimiento, '
      'con "Pagado con"', () async {
    final card = await cards.create(
      DebitCardInput(
        accountId: bancolombia,
        name: 'Débito Bancolombia',
        lastDigits: '1234',
      ),
    );
    await ledger.record(lunch(card: card));

    final balances = await accounts.watchBalances().first;
    final bank = balances.firstWhere((b) => b.account.id == bancolombia);
    expect(bank.balance, cop(950000));
    final totals = BalanceCalculator.summarize(balances).single;
    expect(totals.banks, cop(1450000)); // 950.000 + 500.000
    expect(totals.wallets, cop(80000));
    expect(totals.cash, cop(0));
    expect(totals.available, cop(1530000));

    final tx = (await ledger.watchTransactions().first).single;
    expect(tx.debitCardId, card);
    expect(tx.moneyTrail, 'Pagado con Débito Bancolombia ••1234');
  });

  test('la tarjeta de otra cuenta se rechaza sin escribir nada', () async {
    final card = await cards.create(
      DebitCardInput(accountId: bancolombia, name: 'Débito Bancolombia'),
    );
    await expectLater(
      ledger.record(lunch(account: davivienda, card: card)),
      throwsDomain,
    );
    expect(await ledger.watchTransactions().first, isEmpty);
  });

  test('editar conserva la tarjeta; se puede quitar', () async {
    final card = await cards.create(
      DebitCardInput(accountId: bancolombia, name: 'Débito Bancolombia'),
    );
    final id = await ledger.record(lunch(card: card));
    final tx = (await ledger.watchTransactions().first).single;

    await ledger.update(id, tx.toDraft().withChanges(amount: cop(45000)));
    var after = (await ledger.watchTransactions().first).single;
    expect(after.amount, cop(45000));
    expect(after.debitCardId, card);

    await ledger.update(id, lunch(amount: 45000));
    after = (await ledger.watchTransactions().first).single;
    expect(after.debitCardId, isNull);
    expect(after.moneyTrail, 'Pagado con Bancolombia');
  });

  test(
    'una tarjeta usada no se borra ni cambia de cuenta: se archiva',
    () async {
      final card = await cards.create(
        DebitCardInput(accountId: bancolombia, name: 'Débito Bancolombia'),
      );
      final id = await ledger.record(lunch(card: card));
      // Aunque el movimiento esté eliminado: se puede deshacer.
      await ledger.delete(id);

      await expectLater(cards.deleteIfUnused(card), throwsDomain);
      await expectLater(
        cards.update(
          card,
          DebitCardInput(accountId: davivienda, name: 'Débito Bancolombia'),
        ),
        throwsDomain,
      );
      await cards.update(
        card,
        DebitCardInput(accountId: bancolombia, name: 'Débito principal'),
      );
      await cards.setArchived(card, archived: true);

      await ledger.undoDelete(id);
      // Archivada: no sirve para pagos nuevos…
      await expectLater(ledger.record(lunch(card: card)), throwsDomain);
      // …pero el pago que ya la usaba se puede editar.
      final tx = (await ledger.watchTransactions().first).single;
      await ledger.update(id, tx.toDraft().withChanges(amount: cop(40000)));
      expect(
        (await ledger.watchTransactions().first).single.debitCardLabel,
        'Débito principal',
      );
    },
  );

  test('una tarjeta sin uso se elimina', () async {
    final card = await cards.create(
      DebitCardInput(accountId: bancolombia, name: 'Débito Bancolombia'),
    );
    await cards.deleteIfUnused(card);
    expect(await cards.watchAll().first, isEmpty);
  });

  test('una cuenta con tarjetas no se borra ni pasa a efectivo', () async {
    await cards.create(DebitCardInput(accountId: nequi, name: 'Tarjeta Nequi'));
    await expectLater(accounts.deleteIfUnused(nequi), throwsDomain);
    await expectLater(
      accounts.update(
        nequi,
        AccountInput(
          name: 'Nequi',
          kind: AccountKind.cash,
          currencyCode: 'COP',
          openingBalance: cop(80000),
          openingDate: LocalDate(2026, 1, 1),
        ),
      ),
      throwsDomain,
    );
  });
}

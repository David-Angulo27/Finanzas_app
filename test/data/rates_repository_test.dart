import 'package:drift/drift.dart' show Variable;
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/exchange_rate.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debt_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_rates_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
Money usd(int cents) => Money(cents, 'USD');
final today = LocalDate(2026, 11, 26);

ExchangeRate rate(String text) => ExchangeRate.tryParse(text, 'USD', 'COP')!;
InterestRate interest(String text) =>
    InterestRate.tryParse(text, InterestBasis.monthly)!;
CurrencyExchange exchange(Money original, String value) =>
    CurrencyExchange(original: original, rate: rate(value));

final throwsDomain = throwsA(isA<DomainException>());

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftCardRepository cards;
  late DriftRatesRepository rates;
  late String bank;
  late String dollars;
  late String visa;
  late String shopping;

  Future<Money> balance(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  Future<List<TransactionView>> movements() => ledger.watchTransactions().first;
  Future<List<String>> savedRates() async => [
    for (final r in await rates.watchExchangeRates().first) r.rate.valueText,
  ];
  Future<List<String>> savedInterest() async => [
    for (final r in await rates.watchInterestRates().first) r.rate.label,
  ];
  Future<InstallmentPlanView> plan() async =>
      (await cards.watchPlans(visa).first).single;
  Future<CardSummary> card() async => (await cards.watchCards().first).single;

  Future<String> spend({
    Money? amount,
    CurrencyExchange? x,
    String? accountId,
    int installments = 1,
    InstallmentTerms? terms,
  }) => ledger.record(
    ExpenseDraft(
      date: today,
      amount: amount ?? cop(82000),
      accountId: accountId ?? bank,
      categoryId: shopping,
      description: 'Compra',
      installments: installments,
      terms: terms,
      exchange: x,
    ),
  );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    cards = DriftCardRepository(db, ledger);
    rates = DriftRatesRepository(db);
    Future<String> account(String name, Money opening) => accounts.create(
      AccountInput(
        name: name,
        kind: AccountKind.bank,
        currencyCode: opening.currencyCode,
        openingBalance: opening,
        openingDate: today,
      ),
    );
    bank = await account('Bancolombia', cop(1000000));
    dollars = await account('Dólares', usd(100000));
    visa = await cards.create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(3000000),
        currentDebt: cop(0),
        openingDate: today,
        statementDay: 30,
        dueDay: 15,
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    shopping = cats.firstWhere((c) => c.name == 'Compras').id;
  });

  tearDown(() => db.close());

  group('Historial de tasas', () {
    test('la usada más recientemente va primero y no se repite', () async {
      Future<void> age() => db.customStatement(
        "UPDATE exchange_rates SET last_used_at = '2026-01-01T00:00:00.000'",
      );
      await rates.saveExchangeRate(rate('4.100'));
      await age();
      await rates.saveExchangeRate(rate('4.200'));
      expect(await savedRates(), ['4.200', '4.100']);
      await age();
      await rates.saveExchangeRate(rate('4.100'));
      expect(await savedRates(), ['4.100', '4.200']);
    });

    test('borrar una no cambia lo registrado', () async {
      await spend(x: exchange(usd(2000), '4.100'));
      final saved = (await rates.watchExchangeRates().first).single;
      await rates.deleteExchangeRate(saved.id);
      expect(await savedRates(), isEmpty);
      final tx = (await movements()).single;
      expect(tx.exchange, exchange(usd(2000), '4.100'));
      expect(await balance(bank), cop(918000));
    });

    test('la de interés recuerda la nota', () async {
      await rates.saveInterestRate(interest('1,85'), note: ' La de Visa ');
      await rates.saveInterestRate(interest('1,85'));
      final saved = (await rates.watchInterestRates().first).single;
      expect((saved.rate, saved.note), (interest('1,85'), 'La de Visa'));
      await rates.saveInterestRate(interest('1,85'), note: 'Nueva');
      expect((await rates.watchInterestRates().first).single.note, 'Nueva');
      await rates.deleteInterestRate(saved.id);
      expect(await savedInterest(), isEmpty);
      await expectLater(
        rates.saveInterestRate(const InterestRate(0, InterestBasis.monthly)),
        throwsDomain,
      );
    });
  });

  group('Gasto en otra moneda', () {
    test('guarda importe original, moneda y tasa, y la tasa queda en el '
        'historial', () async {
      await spend(x: exchange(usd(2000), '4.100'));
      final tx = (await movements()).single;
      expect(tx.amount, cop(82000));
      expect(tx.effect, -cop(82000));
      expect(tx.exchange, exchange(usd(2000), '4.100'));
      expect(await balance(bank), cop(918000));
      expect(await savedRates(), ['4.100']);
    });

    test('si no se puede registrar, la tasa tampoco queda', () async {
      await expectLater(
        spend(accountId: 'otra', x: exchange(usd(2000), '4.100')),
        throwsDomain,
      );
      expect(await savedRates(), isEmpty);
    });

    test('editarlo: otra tasa se guarda; la misma, si la borraron, no '
        'vuelve', () async {
      final id = await spend(x: exchange(usd(2000), '4.100'));
      await rates.deleteExchangeRate(
        (await rates.watchExchangeRates().first).single.id,
      );
      final draft = (await movements()).single.toDraft();
      await ledger.update(id, draft.withChanges(description: 'Otra'));
      expect(await savedRates(), isEmpty);
      expect((await movements()).single.exchange!.rate, rate('4.100'));

      await ledger.update(id, draft.withChanges(amount: cop(84000)));
      expect(await savedRates(), ['4.200']);
      expect(await balance(bank), cop(916000));

      // Y puede dejar de ser en dólares.
      await ledger.update(
        id,
        ExpenseDraft(
          date: today,
          amount: cop(50000),
          accountId: bank,
          categoryId: shopping,
        ),
      );
      expect((await movements()).single.exchange, isNull);
    });

    test('eliminarlo y deshacer conserva la conversión', () async {
      final id = await spend(x: exchange(usd(2000), '4.100'));
      await ledger.delete(id);
      expect(await balance(bank), cop(1000000));
      await ledger.undoDelete(id);
      expect((await movements()).single.exchange!.rate, rate('4.100'));
    });
  });

  group('Entre dos monedas', () {
    test('transferir, y eliminarla', () async {
      final id = await ledger.record(
        TransferDraft(
          date: today,
          amount: cop(410000),
          fromAccountId: bank,
          toAccountId: dollars,
          exchange: exchange(usd(10000), '4.100'),
        ),
      );
      expect(await balance(bank), cop(590000));
      expect(await balance(dollars), usd(110000));
      final tx = (await movements()).single;
      expect((tx.amount, tx.effect), (cop(410000), cop(0)));
      // Guardarla otra vez no cambia nada.
      await ledger.update(id, tx.toDraft());
      expect(await balance(dollars), usd(110000));
      await ledger.delete(id);
      expect(await balance(dollars), usd(100000));
    });

    test('pagar desde dólares una tarjeta en pesos', () async {
      await spend(accountId: visa, amount: cop(500000));
      await cards.recordPayment(
        CardPaymentDraft(
          date: today,
          amount: usd(10000),
          fromAccountId: dollars,
          cardId: visa,
          exchange: exchange(cop(410000), '4.100'),
        ),
      );
      expect(await balance(dollars), usd(90000));
      expect((await card()).debt, cop(90000));
    });

    test('prestar dólares que salen de pesos', () async {
      final debts = DriftDebtRepository(db, ledger);
      final ana = await debts.createPerson(const PersonInput(name: 'Ana'));
      await debts.createDebt(
        DebtInput(
          personId: ana,
          direction: DebtDirection.owedToMe,
          amount: usd(10000),
          date: today,
          description: 'Viaje',
          accountId: bank,
          moved: (amount: cop(410000), rate: rate('4.100')),
        ),
      );
      final debt = (await debts.watchDebts().first).single;
      expect(debt.pending, usd(10000));
      expect(await balance(bank), cop(590000));
      // Paga la mitad, con el dólar más caro.
      await ledger.record(
        DebtPaymentDraft(
          date: today,
          amount: cop(210000),
          accountId: bank,
          debtId: debt.id,
          exchange: exchange(usd(5000), '4.200'),
        ),
      );
      final after = (await debts.watchDebts().first).single;
      expect((after.pending, after.paid), (usd(5000), usd(5000)));
      expect(await balance(bank), cop(800000));
    });
  });

  test('un recurrente en dólares se registra con su tasa', () async {
    final recurring = DriftRecurringRepository(db, ledger);
    final id = await recurring.create(
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(82000),
        exchange: exchange(usd(2000), '4.100'),
        accountId: bank,
        categoryId: shopping,
        description: 'Netflix',
        frequency: RecurrenceFrequency.monthly,
        startDate: today,
      ),
    );
    final rule = (await recurring.watchRules().first).single;
    expect(rule.exchange, exchange(usd(2000), '4.100'));
    expect(await savedRates(), ['4.100']);

    // Esta vez el dólar estaba a 4.200.
    await recurring.confirm(
      id,
      today,
      amount: cop(84000),
      exchange: exchange(usd(2000), '4.200'),
    );
    final tx = (await movements()).single;
    expect((tx.amount, tx.original), (cop(84000), usd(2000)));
    // La regla conserva la suya.
    expect(
      (await recurring.watchRules().first).single.exchange!.rate,
      rate('4.100'),
    );
  });

  group('Intereses de las cuotas', () {
    final terms = InstallmentTerms(
      rate: interest('2'),
      fromNumber: 2,
      note: 'El primer mes es gratis',
    );

    Future<String> buy([InstallmentTerms? t]) => spend(
      accountId: visa,
      amount: cop(900000),
      installments: 3,
      terms: t ?? terms,
    );

    test('por defecto es tasa cero', () async {
      await spend(accountId: visa, amount: cop(900000), installments: 3);
      final p = await plan();
      expect(p.terms.isZero, isTrue);
      expect(p.pendingInterest, cop(0));
      expect(p.interestStart, isNull);
      expect(await savedInterest(), isEmpty);
    });

    test('se estiman desde el mes elegido, sin tocar la deuda', () async {
      await buy();
      final p = await plan();
      expect(p.terms, terms);
      expect(p.terms.note, 'El primer mes es gratis');
      expect(
        [for (final i in p.installments) i.interest],
        [null, cop(12000), cop(6000)],
      );
      expect(p.interestStart!.number, 2);
      expect((await card()).debt, cop(900000));
      expect(await savedInterest(), ['2 % mensual']);
      expect(
        (await rates.watchInterestRates().first).single.note,
        'El primer mes es gratis',
      );
    });

    test('un gasto en dólares a cuotas: intereses en la moneda de la '
        'tarjeta', () async {
      await spend(
        accountId: visa,
        amount: cop(820000),
        x: exchange(usd(20000), '4.100'),
        installments: 2,
        terms: InstallmentTerms(rate: interest('2')),
      );
      final p = await plan();
      expect(p.total, cop(820000));
      expect(p.pendingInterest, cop(16400 + 8200));
      final tx = (await movements()).single;
      expect(tx.exchange!.original, usd(20000));
      expect((tx.toDraft() as ExpenseDraft).terms!.rate, interest('2'));
    });

    test('al pagar se registran como cargo, una sola vez', () async {
      await buy(InstallmentTerms(rate: interest('2')));
      final first = (await plan()).installments.first;
      expect(first.pendingInterest, cop(18000));
      final payment = await cards.recordPayment(
        CardPaymentDraft(
          date: today,
          amount: cop(318000),
          fromAccountId: bank,
          cardId: visa,
        ),
        installmentIds: {first.id},
        interest: cop(18000),
      );
      // Deuda 900.000 + 18.000 de intereses − 318.000 del pago.
      expect((await card()).debt, cop(600000));
      expect(await balance(bank), cop(682000));
      final fee = (await movements()).firstWhere(
        (t) => t.type == TransactionType.cardFee,
      );
      expect(fee.categoryName, 'Intereses y comisiones');
      expect(fee.effect, -cop(18000));

      // Sin el pago la cuota vuelve, pero sus intereses ya están.
      await ledger.delete(payment);
      var again = (await plan()).installments.first;
      expect(again.isPaid, isFalse);
      expect(again.isInterestRecorded, isTrue);
      expect(again.pendingInterest, isNull);
      expect((await card()).interestDue(today), cop(0));

      // Y si se borra el cargo, se vuelven a proponer.
      await ledger.delete(fee.id);
      again = (await plan()).installments.first;
      expect(again.pendingInterest, cop(18000));
    });

    test('si el pago falla, no queda el cargo', () async {
      await buy();
      await expectLater(
        cards.recordPayment(
          CardPaymentDraft(
            date: today,
            amount: cop(318000),
            fromAccountId: visa,
            cardId: visa,
          ),
          installmentIds: {(await plan()).installments.first.id},
          interest: cop(18000),
        ),
        throwsDomain,
      );
      expect((await movements()).length, 1);
      expect((await card()).debt, cop(900000));
    });

    test('se pueden cambiar después, aunque haya cuotas pagadas', () async {
      final id = await buy();
      final p = await plan();
      await cards.setInstallmentPaidManually(
        p.installments.first.id,
        paidOn: today,
      );
      await cards.updatePlanTerms(p.id, const InstallmentTerms(note: 'Promo'));
      expect((await plan()).terms, const InstallmentTerms(note: 'Promo'));

      // También al editar la compra.
      final draft = (await movements()).single.toDraft();
      await ledger.update(
        id,
        ExpenseDraft(
          date: draft.date,
          amount: draft.amount,
          accountId: visa,
          categoryId: shopping,
          installments: 3,
          terms: InstallmentTerms(rate: interest('1,5')),
        ),
      );
      expect((await plan()).terms.rate, interest('1,5'));
      expect((await plan()).paidCount, 1);

      await expectLater(
        cards.updatePlanTerms(
          p.id,
          InstallmentTerms(rate: interest('2'), fromNumber: 4),
        ),
        throwsDomain,
      );
    });

    test('una edición rápida no los pierde', () async {
      final id = await buy();
      final draft = (await movements()).single.toDraft();
      await ledger.update(id, draft.withChanges(amount: cop(600000)));
      final p = await plan();
      expect(p.total, cop(600000));
      expect(p.terms, terms);
    });

    test('también en un plan anterior a la app, en dólares', () async {
      final old = await cards.create(
        CardInput(
          name: 'Master',
          currencyCode: 'USD',
          creditLimit: usd(500000),
          currentDebt: usd(30000),
          openingDate: today,
          statementDay: 30,
          dueDay: 15,
        ),
      );
      await cards.createLegacyPlan(
        LegacyPlanInput(
          cardId: old,
          description: 'Portátil',
          totalCount: 6,
          paidCount: 3,
          pending: usd(30000),
          nextDue: LocalDate(2026, 12, 15),
          terms: InstallmentTerms(rate: interest('1'), fromNumber: 5),
        ),
      );
      final p = (await cards.watchPlans(old).first).single;
      expect(
        [for (final i in p.installments) i.interest],
        [null, usd(200), usd(100)],
      );
    });
  });

  test('un movimiento normal no guarda ninguna conversión', () async {
    await spend();
    final row = await db
        .customSelect(
          'SELECT original_amount, original_currency, exchange_rate '
          'FROM transactions WHERE description = ?',
          variables: [Variable.withString('Compra')],
        )
        .getSingle();
    expect(row.data.values, everyElement(isNull));
  });
}

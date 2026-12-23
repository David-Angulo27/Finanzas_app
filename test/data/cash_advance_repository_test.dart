import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/cash_advance.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/reports/reports.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);
final today = d(2026, 11, 26);

/// Avances de tarjeta (D100): saldos, comisión, cuotas y borrado.
void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftCardRepository cards;
  late String bank;
  late String visa;

  Future<CurrencyTotals> totals() async =>
      BalanceCalculator.summarize(await accounts.watchBalances().first).single;

  Future<Money> balanceOf(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  Future<CardSummary> card() async =>
      (await cards.watchCards().first).firstWhere((c) => c.account.id == visa);

  Future<String> advance({
    int amount = 500000,
    int installments = 12,
    int? fee,
    AdvanceFeeMode mode = AdvanceFeeMode.financed,
    InstallmentTerms? terms,
  }) => cards.recordCashAdvance(
    CashAdvanceInput(
      advance: CashAdvanceDraft(
        date: today,
        amount: cop(amount),
        cardId: visa,
        toAccountId: bank,
        description: 'Avance para el arriendo',
        installments: installments,
        terms: terms,
      ),
      fee: fee == null ? null : cop(fee),
      feeMode: mode,
    ),
  );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    cards = DriftCardRepository(db, ledger);
    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(100000),
        openingDate: today,
      ),
    );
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
  });
  tearDown(() => db.close());

  test(r'$500.000: la cuenta y la deuda suben, el cupo baja y no es '
      'ingreso', () async {
    await advance();
    expect(await balanceOf(bank), cop(600000));
    final c = await card();
    expect(c.debt, cop(500000));
    expect(c.availableCredit, cop(2500000));
    final t = await totals();
    expect(t.available, cop(600000));
    expect(t.debt, cop(500000));
    expect(t.netWorth, cop(100000), reason: 'el patrimonio no cambia');

    final tx = (await ledger.watchTransactions().first).single;
    expect(tx.type, TransactionType.cashAdvance);
    expect(tx.effect, cop(0));
    expect(tx.amount, cop(500000));
    expect(ReportRules.incomeOf(tx), isNull);
    expect(ReportRules.spendingOf(tx), isNull);
    expect(tx.toDraft(), isA<CashAdvanceDraft>());
  });

  test(
    'crea su plan de cuotas, ligado al avance (también a 1 cuota)',
    () async {
      await advance(installments: 1);
      final plan = (await cards.watchPlans(visa).first).single;
      expect(plan.isAdvance, isTrue);
      expect(plan.title, 'Avance para el arriendo');
      expect(plan.toAccountName, 'Bancolombia');
      expect(plan.count, 1);
      expect(plan.installments.single.dueDate, d(2026, 12, 15));
    },
  );

  test('comisión cobrada por la tarjeta: la deuda sube con ella y es un '
      'gasto, una sola vez', () async {
    await advance(fee: 15000);
    expect(await balanceOf(bank), cop(600000));
    expect((await card()).debt, cop(515000));
    final txs = await ledger.watchTransactions().first;
    final spent = txs
        .map(ReportRules.spendingOf)
        .nonNulls
        .fold(cop(0), (s, m) => s + m);
    expect(spent, cop(15000));
    expect((await cards.watchPlans(visa).first).single.advanceFee, cop(15000));
    expect(
      (await cards.watchPlans(visa).first).single.total,
      cop(500000),
      reason: 'el plan es solo el capital del avance',
    );
  });

  test('comisión descontada: la cuenta recibe menos y la deuda es el '
      'avance', () async {
    await advance(fee: 15000, mode: AdvanceFeeMode.deducted);
    expect(await balanceOf(bank), cop(585000));
    expect((await card()).debt, cop(500000));
    expect((await totals()).netWorth, cop(85000));
  });

  test('eliminar el avance se lleva su comisión y su plan; deshacer los '
      'devuelve', () async {
    final id = await advance(fee: 15000);
    await ledger.delete(id);
    expect((await card()).debt, cop(0));
    expect(await balanceOf(bank), cop(100000));
    expect(await cards.watchPlans(visa).first, isEmpty);

    await ledger.undoDelete(id);
    expect((await card()).debt, cop(515000));
    expect((await cards.watchPlans(visa).first).single.isAdvance, isTrue);
  });

  test(
    'una comisión eliminada antes no vuelve al deshacer el avance',
    () async {
      final id = await advance(fee: 15000);
      final fee = (await ledger.watchTransactions().first).firstWhere(
        (t) => t.type == TransactionType.cardFee,
      );
      await ledger.delete(fee.id);
      await ledger.delete(id);
      await ledger.undoDelete(id);
      expect((await card()).debt, cop(500000));
    },
  );

  test('el pago de la tarjeta marca solo las cuotas elegidas', () async {
    await advance();
    final plan = (await cards.watchPlans(visa).first).single;
    await cards.recordPayment(
      CardPaymentDraft(
        date: d(2026, 12, 15),
        amount: plan.installments.first.principal,
        fromAccountId: bank,
        cardId: visa,
      ),
      installmentIds: {plan.installments.first.id},
    );
    final after = (await cards.watchPlans(visa).first).single;
    expect(after.paidCount, 1);
    expect(
      after.pendingPrincipal,
      cop(500000) - plan.installments.first.principal,
    );
  });

  test(
    'con cuotas pagadas no se cambia el importe, sí los intereses',
    () async {
      final id = await advance();
      final plan = (await cards.watchPlans(visa).first).single;
      await cards.setInstallmentPaidManually(
        plan.installments.first.id,
        paidOn: today,
      );
      final tx = (await ledger.watchTransactions().first).single;
      final draft = tx.toDraft() as CashAdvanceDraft;
      await expectLater(
        ledger.update(
          id,
          CashAdvanceDraft(
            date: draft.date,
            amount: cop(600000),
            cardId: visa,
            toAccountId: bank,
            installments: 12,
          ),
        ),
        throwsA(isA<DomainException>()),
      );
      final rate = InterestRate.tryParse('1,9', InterestBasis.monthly);
      await ledger.update(
        id,
        CashAdvanceDraft(
          date: draft.date,
          amount: draft.amount,
          cardId: visa,
          toAccountId: bank,
          installments: 12,
          terms: InstallmentTerms(rate: rate),
        ),
      );
      final edited = (await cards.watchPlans(visa).first).single;
      expect(edited.terms.rate, rate);
      expect(edited.paidCount, 1);
    },
  );

  test('el dinero no llega a una tarjeta ni a una deuda', () async {
    final other = await cards.create(
      CardInput(
        name: 'Master',
        currencyCode: 'COP',
        creditLimit: cop(1000000),
        currentDebt: cop(0),
        openingDate: today,
        statementDay: 30,
        dueDay: 15,
      ),
    );
    await expectLater(
      cards.recordCashAdvance(
        CashAdvanceInput(
          advance: CashAdvanceDraft(
            date: today,
            amount: cop(100000),
            cardId: visa,
            toAccountId: other,
          ),
        ),
      ),
      throwsA(isA<DomainException>()),
    );
    expect(await ledger.watchTransactions().first, isEmpty);
  });
}

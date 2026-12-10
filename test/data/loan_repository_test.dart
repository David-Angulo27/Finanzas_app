import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_loan_repository.dart';
import 'package:finanzas_app/data/repositories/drift_reconciliation_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:finanzas_app/domain/reconciliation/reconciliation.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/domain/reports/reports.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 12, 10);

Matcher domainError(String text) => throwsA(
  isA<DomainException>().having((e) => e.message, 'mensaje', contains(text)),
);

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftLoanRepository loans;
  late String bank;

  Future<CurrencyTotals> totals() async =>
      BalanceCalculator.summarize(await accounts.watchBalances().first).single;

  Future<Loan> loan(String id) async =>
      (await loans.watchLoans().first).firstWhere((l) => l.id == id);

  Future<List<TransactionView>> txs() => ledger.watchTransactions().first;

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');

  LoanInput input({
    String name = 'Préstamo',
    int principal = 1000000,
    int? pending,
    int installment = 340022,
    int insurance = 0,
    int prior = 0,
    int count = 3,
    String? deposit,
    InterestRate? rate = const InterestRate(10000, InterestBasis.monthly),
  }) => LoanInput(
    name: name,
    terms: LoanTerms(
      principal: cop(principal),
      rate: rate,
      termCount: count,
      installment: cop(installment),
      insurance: cop(insurance),
      firstDue: LocalDate(2027, 1, 15),
      priorPaidCount: prior,
    ),
    pending: cop(pending ?? principal),
    startDate: today,
    depositAccountId: deposit,
  );

  Future<String> pay(
    String id, {
    int amount = 340022,
    int interest = 10000,
    int insurance = 0,
  }) => loans.recordPayment(
    LoanPaymentInput(
      loanId: id,
      date: today,
      amount: cop(amount),
      fromAccountId: bank,
      interest: cop(interest),
      insurance: cop(insurance),
    ),
  );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    loans = DriftLoanRepository(db, ledger);
    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(500000),
        openingDate: today,
      ),
    );
  });

  tearDown(() => db.close());

  test('nuevo: el dinero llega a la cuenta y se debe lo mismo', () async {
    final id = await loans.create(input(deposit: bank));
    final t = await totals();
    expect(t.available, cop(1500000));
    expect(t.debt, cop(1000000));
    final l = await loan(id);
    expect(l.pending, cop(1000000));
    expect(l.next!.total, cop(340022));
    expect(l.disbursementId, isNotNull);
    final tx = (await txs()).single;
    expect(tx.type, TransactionType.bankLoan);
    expect(tx.mainLine.accountName, 'Bancolombia');
    expect(tx.effect, cop(0));
  });

  test('sin cuenta de llegada: solo la deuda', () async {
    final id = await loans.create(input());
    final t = await totals();
    expect(t.available, cop(500000));
    expect(t.debt, cop(1000000));
    expect((await loan(id)).disbursementId, isNull);
    expect(await txs(), isEmpty);
  });

  test('ya empezado: cuenta lo que falta y sigue en su cuota', () async {
    final id = await loans.create(input(pending: 669978, prior: 1));
    final l = await loan(id);
    expect(l.pending, cop(669978));
    expect(l.paidCapital, cop(330022));
    expect(l.next!.number, 2);
    expect(l.next!.dueDate, LocalDate(2027, 1, 15));
    expect((await totals()).debt, cop(669978));
  });

  test('pagar una cuota baja la cuenta y, por el capital, la deuda', () async {
    final id = await loans.create(input(deposit: bank));
    await pay(id);
    final t = await totals();
    expect(t.available, cop(1159978));
    expect(t.debt, cop(669978));
    final l = await loan(id);
    expect(l.paidCount, 1);
    expect(l.costPaid, cop(10000));
    expect(l.next!.number, 2);
    expect(l.next!.dueDate, LocalDate(2027, 2, 15));
    final tx = (await txs()).first;
    expect(tx.type, TransactionType.bankLoanPayment);
    expect(tx.amount, cop(340022));
    expect(tx.effect, cop(-10000));
    expect(tx.categoryName, 'Intereses y comisiones');
    expect(tx.loanSplit!.interest, cop(10000));
  });

  test('pagar todas las cuotas propuestas deja el préstamo en cero', () async {
    final id = await loans.create(input(deposit: bank, insurance: 2000));
    for (var n = 1; n <= 3; n++) {
      final next = (await loan(id)).next!;
      expect(next.number, n);
      await loans.recordPayment(
        LoanPaymentInput(
          loanId: id,
          date: today,
          amount: next.total,
          fromAccountId: bank,
          interest: next.interest,
          insurance: next.insurance,
        ),
      );
    }
    final l = await loan(id);
    expect(l.isPaidOff, isTrue);
    expect(l.paidCount, 3);
    expect((await totals()).debt, cop(0));
  });

  test('eliminar una cuota la deja pendiente, y se puede deshacer', () async {
    final id = await loans.create(input(deposit: bank));
    final paid = await pay(id);
    await ledger.delete(paid);
    expect((await loan(id)).paidCount, 0);
    expect((await loan(id)).pending, cop(1000000));
    expect((await loan(id)).paymentCount, 0);
    await ledger.undoDelete(paid);
    expect((await loan(id)).paidCount, 1);
    expect((await loan(id)).pending, cop(669978));
  });

  test('corregir los intereses de una cuota cambia lo que se debe', () async {
    final id = await loans.create(input(deposit: bank));
    final paid = await pay(id);
    final was = (await txs()).first.toDraft() as LoanPaymentDraft;
    await ledger.update(
      paid,
      LoanPaymentDraft(
        date: was.date,
        amount: was.amount,
        fromAccountId: was.fromAccountId,
        loanId: was.loanId,
        interest: cop(12000),
        insurance: cop(3000),
        categoryId: was.categoryId,
      ),
    );
    final l = await loan(id);
    expect(l.pending, cop(674978));
    expect(l.costPaid, cop(15000));
    expect(l.paidCount, 1);
    expect((await totals()).available, cop(1159978));
    expect(await count('loan_payments'), 1);
  });

  test(
    'una cuota no se convierte en otra cosa ni cambia de préstamo',
    () async {
      final id = await loans.create(input(deposit: bank));
      final other = await loans.create(input(name: 'Otro'));
      final paid = await pay(id);
      final was = (await txs()).first.toDraft() as LoanPaymentDraft;
      await expectLater(
        ledger.update(
          paid,
          ExpenseDraft(
            date: today,
            amount: cop(1000),
            accountId: bank,
            categoryId: was.categoryId,
          ),
        ),
        domainError('no puede cambiar'),
      );
      await expectLater(
        ledger.update(
          paid,
          LoanPaymentDraft(
            date: today,
            amount: was.amount,
            fromAccountId: bank,
            loanId: other,
            interest: was.interest,
            insurance: was.insurance,
            categoryId: was.categoryId,
          ),
        ),
        domainError('no puede cambiar'),
      );
      expect((await loan(id)).paidCount, 1);
    },
  );

  test('pagar de más se rechaza y no queda nada a medias', () async {
    final id = await loans.create(input(deposit: bank));
    await expectLater(pay(id, amount: 1010001), domainError('más de capital'));
    expect((await loan(id)).paidCount, 0);
    expect(await count('loan_payments'), 0);
    expect((await totals()).available, cop(1500000));
  });

  test('el dinero del préstamo no se elimina suelto', () async {
    final id = await loans.create(input(deposit: bank));
    await expectLater(
      ledger.delete((await loan(id)).disbursementId!),
      domainError('dinero de un préstamo'),
    );
    expect((await totals()).available, cop(1500000));
  });

  test('editar el valor cambia también el dinero que entró', () async {
    final id = await loans.create(input(deposit: bank));
    await loans.update(
      id,
      input(name: 'Viaje', principal: 1200000, installment: 420000),
    );
    final l = await loan(id);
    expect(l.name, 'Viaje');
    expect(l.pending, cop(1200000));
    expect(l.terms.installment, cop(420000));
    expect((await totals()).available, cop(1700000));
  });

  test('editar con pagos no puede dejar la deuda al revés', () async {
    final id = await loans.create(input(deposit: bank));
    await pay(id);
    await expectLater(
      loans.update(id, input(principal: 300000)),
      domainError('más de capital'),
    );
    final old = await loans.create(input(name: 'Viejo', pending: 700000));
    await pay(old);
    await expectLater(
      loans.update(old, input(name: 'Viejo', pending: 300000)),
      domainError('por más de lo que dices'),
    );
    expect((await loan(id)).pending, cop(669978));
    expect((await loan(old)).pending, cop(369978));
  });

  test('eliminar: sin pagos se quita todo; con pagos, no', () async {
    final id = await loans.create(input(deposit: bank));
    final paid = await pay(id);
    await expectLater(loans.delete(id), domainError('pagos registrados'));
    await ledger.delete(paid);
    await loans.delete(id);
    expect(await loans.watchLoans().first, isEmpty);
    expect(await txs(), isEmpty);
    expect((await totals()).available, cop(500000));
    expect(await count('loan_details'), 0);
    expect(await count('loan_payments'), 0);
    expect(await count('entries'), 0);
  });

  test('dos préstamos no se mezclan', () async {
    final a = await loans.create(input(deposit: bank));
    final b = await loans.create(
      input(name: 'Otro', principal: 2000000, installment: 700000),
    );
    await pay(a);
    expect((await loan(a)).pending, cop(669978));
    expect((await loan(b)).pending, cop(2000000));
    expect((await loan(b)).paidCount, 0);
  });

  test('no repite el nombre de una cuenta', () async {
    await expectLater(
      loans.create(input(name: 'bancolombia')),
      domainError('Ya existe'),
    );
  });

  test('archivado sigue contando en lo que se debe', () async {
    final id = await loans.create(input());
    await accounts.setArchived(id, archived: true);
    expect((await loan(id)).account.isArchived, isTrue);
    expect((await totals()).debt, cop(1000000));
  });

  test('guarda la tasa en las tasas guardadas', () async {
    await loans.create(input());
    expect(await count('interest_rates'), 1);
    await loans.create(input(name: 'Sin', rate: null, installment: 333333));
    expect(await count('interest_rates'), 1);
  });

  test('se concilia con lo que dice el extracto', () async {
    final id = await loans.create(input(deposit: bank));
    final l = await loan(id);
    final repo = DriftReconciliationRepository(db, ledger);
    final r = await repo.reconcile(
      ReconciliationInput(
        accountId: id,
        date: today,
        realBalance: ReconciliationRules.balanceFromStatement(
          l.account,
          cop(1000500),
        ),
        reason: 'Intereses de unos días',
      ),
    );
    expect(r.matched, isFalse);
    expect((await loan(id)).pending, cop(1000500));
    expect((await loan(id)).paidCount, 0);
  });

  group('abonos', () {
    Future<String> extra(
      String id,
      int amount, [
      LoanExtraMode mode = LoanExtraMode.shorterTerm,
    ]) => loans.recordExtra(
      LoanExtraInput(
        loanId: id,
        date: today,
        amount: cop(amount),
        fromAccountId: bank,
        mode: mode,
      ),
    );

    test('baja la deuda, no cuenta como cuota ni como gasto', () async {
      final id = await loans.create(input());
      await extra(id, 400000);
      final l = await loan(id);
      expect(l.pending, cop(600000));
      expect(l.paidCount, 0);
      expect(l.hasExtras, isTrue);
      expect(l.next!.number, 1);
      expect(l.terms.installment, cop(340022));
      expect(l.installmentCount, 2);
      final [tx] = await txs();
      expect(tx.effect.isZero, isTrue);
      expect(tx.loanSplit!.kind, LoanPaymentKind.extra);
      expect((await totals()).available, cop(100000));
    });

    test('pagar menos: la cuota nueva vale desde ahí', () async {
      final id = await loans.create(input());
      await extra(id, 400000, LoanExtraMode.lowerInstallment);
      var l = await loan(id);
      expect(l.terms.installment, cop(204013));
      expect(l.schedule, hasLength(3));
      // Al eliminar el abono vuelve la de antes.
      await ledger.delete((await txs()).single.id);
      l = await loan(id);
      expect(l.terms.installment, cop(340022));
      expect(l.pending, cop(1000000));
    });

    test('corregir el abono no lo vuelve una cuota', () async {
      final id = await loans.create(input());
      final tx = await extra(id, 400000, LoanExtraMode.lowerInstallment);
      final draft = (await txs()).single.toDraft() as LoanPaymentDraft;
      expect(draft.newInstallment, cop(204013));
      await ledger.update(
        tx,
        LoanPaymentDraft(
          date: draft.date,
          amount: cop(300000),
          fromAccountId: bank,
          loanId: id,
          kind: draft.kind,
          newInstallment: cop(240000),
          interest: draft.interest,
          insurance: draft.insurance,
          categoryId: draft.categoryId,
        ),
      );
      final l = await loan(id);
      expect(l.pending, cop(700000));
      expect(l.paidCount, 0);
      expect(l.terms.installment, cop(240000));
    });

    test('editar el préstamo corrige la cuota que dejó el abono', () async {
      final id = await loans.create(input());
      await extra(id, 400000, LoanExtraMode.lowerInstallment);
      await loans.update(id, input(installment: 205000));
      expect((await loan(id)).terms.installment, cop(205000));
      await ledger.delete((await txs()).single.id);
      expect((await loan(id)).terms.installment, cop(340022));
    });

    test('editar acepta una cuota que ya alcanza, gracias al abono', () async {
      // 1 % de 1.000.000 son 10.000: con esa cuota no bastaba al principio.
      final id = await loans.create(input());
      await extra(id, 490000);
      await loans.update(id, input(installment: 9000));
      expect((await loan(id)).terms.installment, cop(9000));
      await expectLater(
        loans.update(id, input(installment: 5000)),
        domainError('nunca terminarías'),
      );
    });

    test('no se abona más de lo que se debe', () async {
      final id = await loans.create(input(pending: 300000));
      await expectLater(extra(id, 300001), throwsA(isA<DomainException>()));
      expect(await txs(), isEmpty);
      await extra(id, 300000, LoanExtraMode.lowerInstallment);
      expect((await loan(id)).isPaidOff, isTrue);
    });

    test('con un abono ya no se puede eliminar el préstamo', () async {
      final id = await loans.create(input());
      await extra(id, 100000);
      await expectLater(loans.delete(id), domainError('pagos registrados'));
    });
  });

  test('esencial por defecto; se puede marcar flexible', () async {
    final id = await loans.create(input());
    expect((await loan(id)).priority, RecurringPriority.essential);
    await loans.updatePriority(id, RecurringPriority.flexible);
    expect((await loan(id)).priority, RecurringPriority.flexible);
    // Editarlo no la cambia.
    await loans.update(id, input(name: 'Otro'));
    expect((await loan(id)).priority, RecurringPriority.flexible);
    await expectLater(
      loans.updatePriority('nada', RecurringPriority.flexible),
      domainError('no existe'),
    );
  });

  test('informes: lo que bajó la deuda y lo que fue gasto', () async {
    final id = await loans.create(input());
    await pay(id, insurance: 2000);
    await loans.recordExtra(
      LoanExtraInput(
        loanId: id,
        date: today,
        amount: cop(50000),
        fromAccountId: bank,
        mode: LoanExtraMode.shorterTerm,
      ),
    );
    final paid = ReportRules.loanPayments(
      await txs(),
      period: ReportRange.thisMonth.periodAt(today),
      currencyCode: 'COP',
    );
    expect(paid.cost, cop(12000));
    expect(paid.capital, cop(340022 - 12000 + 50000));
  });
}

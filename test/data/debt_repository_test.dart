import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debt_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftDebtRepository debts;
  late String bank;
  late String juan;

  Future<Money> balance(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  Future<Debt> debt(String id) async =>
      (await debts.watchDebts().first).firstWhere((d) => d.id == id);

  Future<CurrencyTotals> totals() async =>
      BalanceCalculator.summarize(await accounts.watchBalances().first).single;

  DebtPaymentDraft payment(String debtId, int amount) => DebtPaymentDraft(
    date: today,
    amount: cop(amount),
    accountId: bank,
    debtId: debtId,
  );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    debts = DriftDebtRepository(db, ledger);
    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: today,
      ),
    );
    juan = await debts.createPerson(const PersonInput(name: 'Juan'));
  });

  tearDown(() => db.close());

  Future<String> lend(
    int amount, {
    DebtDirection direction = DebtDirection.owedToMe,
    bool movesMoney = true,
    String description = 'Préstamo',
  }) => debts.createDebt(
    DebtInput(
      personId: juan,
      direction: direction,
      amount: cop(amount),
      date: today,
      description: description,
      dueDate: LocalDate(2026, 12, 15),
      accountId: movesMoney ? bank : null,
    ),
  );

  group('Personas', () {
    test('nombre único sin distinguir mayúsculas; archivar y borrar', () async {
      await expectLater(
        debts.createPerson(const PersonInput(name: 'juan')),
        throwsA(isA<DomainException>()),
      );
      final ana = await debts.createPerson(const PersonInput(name: 'Ana'));
      await debts.deletePersonIfUnused(ana);
      await lend(1000);
      await expectLater(
        debts.deletePersonIfUnused(juan),
        throwsA(isA<DomainException>()),
      );
      await debts.setPersonArchived(juan, archived: true);
      expect((await debts.watchPeople().first).single.isArchived, isTrue);
      await expectLater(lend(1000), throwsA(isA<DomainException>()));
    });
  });

  group('Deudas', () {
    test(r'le presto $100.000 a Juan desde el banco', () async {
      final id = await lend(100000);
      expect(await balance(bank), cop(900000));
      final d = await debt(id);
      expect(d.pending, cop(100000));
      expect(d.person.name, 'Juan');
      expect(d.dueDate, LocalDate(2026, 12, 15));
      // No es gasto: el patrimonio no cambia, solo pasa a "te deben".
      final t = await totals();
      expect(t.available, cop(900000));
      expect(t.receivable, cop(100000));
      expect(t.netWorth, cop(1000000));
      final loan = (await ledger.watchTransactions().first).single;
      expect(loan.type, TransactionType.loan);
      expect(loan.effect, cop(0));
    });

    test('deuda que ya existía: sin mover dinero', () async {
      final id = await lend(50000, movesMoney: false);
      expect(await balance(bank), cop(1000000));
      expect((await debt(id)).pending, cop(50000));
      expect(await ledger.watchTransactions().first, isEmpty);
    });

    test('pagos parciales hasta saldarla; pagar de más se rechaza', () async {
      final id = await lend(100000);
      await ledger.record(payment(id, 30000));
      var d = await debt(id);
      expect(d.pending, cop(70000));
      expect(d.paid, cop(30000));
      expect(d.total, cop(100000));
      await expectLater(
        ledger.record(payment(id, 70001)),
        throwsA(isA<DomainException>()),
      );
      await ledger.record(payment(id, 70000));
      d = await debt(id);
      expect(d.isSettled, isTrue);
      expect(await balance(bank), cop(1000000));
    });

    test('yo debo: el préstamo entra y el pago sale', () async {
      final id = await lend(200000, direction: DebtDirection.iOwe);
      expect(await balance(bank), cop(1200000));
      expect((await totals()).debt, cop(200000));
      await ledger.record(payment(id, 200000));
      expect(await balance(bank), cop(1000000));
      expect((await debt(id)).isSettled, isTrue);
    });

    test('editar un pago no cuenta su propio importe', () async {
      final id = await lend(100000);
      final p = await ledger.record(payment(id, 40000));
      await ledger.update(p, payment(id, 100000));
      expect((await debt(id)).isSettled, isTrue);
    });

    test('no se elimina el préstamo de una deuda con pagos', () async {
      final id = await lend(100000);
      final loanId = (await ledger.watchTransactions().first).single.id;
      await ledger.record(payment(id, 40000));
      await expectLater(ledger.delete(loanId), throwsA(isA<DomainException>()));
      // Ni bajar el préstamo por debajo de lo pagado.
      final loan = (await ledger.watchTransactions().first).firstWhere(
        (t) => t.id == loanId,
      );
      await expectLater(
        ledger.update(loanId, loan.toDraft().withChanges(amount: cop(39999))),
        throwsA(isA<DomainException>()),
      );
      expect((await debt(id)).pending, cop(60000));
    });

    test('deshacer la eliminación de un pago vuelve a validar', () async {
      final id = await lend(100000);
      final first = await ledger.record(payment(id, 60000));
      await ledger.delete(first);
      await ledger.record(payment(id, 50000));
      await expectLater(
        ledger.undoDelete(first),
        throwsA(isA<DomainException>()),
      );
      expect((await debt(id)).pending, cop(50000));
    });

    test(
      'editar descripción, persona, vencimiento e importe inicial',
      () async {
        final id = await lend(80000, movesMoney: false);
        final ana = await debts.createPerson(const PersonInput(name: 'Ana'));
        await ledger.record(payment(id, 30000));
        await debts.updateDebt(
          id,
          DebtEditInput(
            personId: ana,
            description: 'Celular',
            initialAmount: cop(90000),
          ),
        );
        final d = await debt(id);
        expect(d.description, 'Celular');
        expect(d.person.name, 'Ana');
        expect(d.dueDate, isNull);
        expect(d.pending, cop(60000));
        await expectLater(
          debts.updateDebt(
            id,
            DebtEditInput(
              personId: ana,
              description: 'Celular',
              initialAmount: cop(29999),
            ),
          ),
          throwsA(isA<DomainException>()),
        );
      },
    );

    test('las descripciones de deudas pueden repetirse', () async {
      await lend(1, description: 'Bancolombia');
      await lend(1, description: 'Bancolombia');
      expect(await debts.watchDebts().first, hasLength(2));
    });

    test('borrar: solo una deuda sin movimientos', () async {
      final empty = await lend(5000, movesMoney: false);
      await debts.deleteDebtIfUnused(empty);
      final withLoan = await lend(5000);
      await expectLater(
        debts.deleteDebtIfUnused(withLoan),
        throwsA(isA<DomainException>()),
      );
      // Si se elimina el préstamo, la deuda queda vacía (no se muestra).
      final loanId = (await ledger.watchTransactions().first).single.id;
      await ledger.delete(loanId);
      expect((await debt(withLoan)).isEmpty, isTrue);
    });
  });
}

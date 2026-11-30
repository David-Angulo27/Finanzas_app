import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_reconciliation_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/reconciliation/reconciliation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftReconciliationRepository reconciliations;
  late String bank;
  late String visa;
  late String food;
  late String purchase;

  Future<Money> balance(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  Future<TransactionView> tx(String id) async =>
      (await ledger.watchTransactions().first).firstWhere((t) => t.id == id);

  RefundDraft refund(int amount, {String? to, LocalDate? date}) => RefundDraft(
    date: date ?? today,
    amount: cop(amount),
    originalId: purchase,
    accountId: to ?? visa,
  );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    reconciliations = DriftReconciliationRepository(db, ledger);
    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: LocalDate(2026, 11, 1),
      ),
    );
    visa = await DriftCardRepository(db, ledger).create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(3000000),
        currentDebt: cop(0),
        openingDate: LocalDate(2026, 11, 1),
        statementDay: 30,
        dueDay: 15,
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    food = cats.firstWhere((c) => c.name == 'Alimentación').id;
    purchase = await ledger.record(
      ExpenseDraft(
        date: LocalDate(2026, 11, 20),
        amount: cop(200000),
        accountId: visa,
        categoryId: food,
        description: 'Zapatos',
      ),
    );
  });

  tearDown(() => db.close());

  group('Devoluciones', () {
    test(
      'a la tarjeta: la deuda baja y el gasto original lo muestra',
      () async {
        final id = await ledger.record(refund(50000));
        expect(await balance(visa), cop(-150000));
        final r = await tx(id);
        expect(r.type, TransactionType.refund);
        expect(r.refundOfId, purchase);
        expect(r.categoryId, food, reason: 'hereda la categoría del gasto');
        expect((await tx(purchase)).refunded, cop(50000));
        // El disponible no cambia: la compra y la devolución son de la tarjeta.
        final totals = BalanceCalculator.summarize(
          await accounts.watchBalances().first,
        ).single;
        expect(totals.available, cop(1000000));
        expect(totals.debt, cop(150000));
      },
    );

    test('a otra cuenta (p. ej. en efectivo o al banco)', () async {
      await ledger.record(refund(200000, to: bank));
      expect(await balance(bank), cop(1200000));
      expect(await balance(visa), cop(-200000));
    });

    test('parciales hasta el total, nunca más', () async {
      await ledger.record(refund(120000));
      await ledger.record(refund(80000));
      await expectLater(
        ledger.record(refund(1)),
        throwsA(isA<DomainException>()),
      );
      expect((await tx(purchase)).refunded, cop(200000));
    });

    test('editar una devolución no cuenta su propio importe', () async {
      final id = await ledger.record(refund(150000));
      await ledger.update(id, refund(200000));
      expect(await balance(visa), cop(0));
      await expectLater(
        ledger.update(id, refund(200001)),
        throwsA(isA<DomainException>()),
      );
    });

    test('no se mueve a otro gasto ni cambia de tipo', () async {
      final id = await ledger.record(refund(1000));
      final other = await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(5000),
          accountId: bank,
          categoryId: food,
        ),
      );
      await expectLater(
        ledger.update(
          id,
          RefundDraft(
            date: today,
            amount: cop(1000),
            originalId: other,
            accountId: visa,
          ),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test(
      'el gasto con devoluciones no se elimina ni baja de lo devuelto',
      () async {
        final id = await ledger.record(refund(80000));
        await expectLater(
          ledger.delete(purchase),
          throwsA(isA<DomainException>()),
        );
        final draft = (await tx(purchase)).toDraft();
        await expectLater(
          ledger.update(purchase, draft.withChanges(amount: cop(79999))),
          throwsA(isA<DomainException>()),
        );
        await ledger.update(purchase, draft.withChanges(amount: cop(80000)));
        // Sin devoluciones activas, ya se puede eliminar.
        await ledger.delete(id);
        await ledger.delete(purchase);
        expect(await balance(visa), cop(0));
      },
    );

    test('deshacer la eliminación vuelve a validar el tope', () async {
      final first = await ledger.record(refund(150000));
      await ledger.delete(first);
      await ledger.record(refund(100000));
      await expectLater(
        ledger.undoDelete(first),
        throwsA(isA<DomainException>()),
      );
      // Nada quedó a medias: la primera sigue eliminada.
      expect(await balance(visa), cop(-100000));
    });
  });

  group('Conciliación', () {
    test(r'app $900.000 vs banco $850.000: ajuste de −$50.000', () async {
      await ledger.record(
        ExpenseDraft(
          date: LocalDate(2026, 11, 10),
          amount: cop(100000),
          accountId: bank,
          categoryId: food,
        ),
      );
      final r = await reconciliations.reconcile(
        ReconciliationInput(
          accountId: bank,
          date: today,
          realBalance: cop(850000),
          reason: 'Comisión no registrada',
        ),
      );
      expect(r.appBalance, cop(900000));
      expect(r.difference, cop(-50000));
      expect(await balance(bank), cop(850000));
      final adjustment = await tx(r.adjustmentId!);
      expect(adjustment.type, TransactionType.adjustment);
      expect(adjustment.description, 'Comisión no registrada');
      expect(adjustment.effect, cop(-50000));
      expect((await reconciliations.watchAll().first).single.matched, isFalse);
    });

    test('si cuadra, queda registrada sin ajuste', () async {
      final r = await reconciliations.reconcile(
        ReconciliationInput(
          accountId: bank,
          date: today,
          realBalance: cop(1000000),
        ),
      );
      expect(r.adjustmentId, isNull);
      expect(r.matched, isTrue);
      expect((await ledger.watchTransactions().first), hasLength(1));
    });

    test('compara con el saldo a la fecha, no con el de hoy', () async {
      await ledger.record(
        ExpenseDraft(
          date: LocalDate(2026, 11, 28),
          amount: cop(300000),
          accountId: bank,
          categoryId: food,
        ),
      );
      expect(await reconciliations.balanceAt(bank, today), cop(1000000));
      expect(
        await reconciliations.balanceAt(bank, LocalDate(2026, 11, 28)),
        cop(700000),
      );
    });

    test('sin motivo no registra nada', () async {
      await expectLater(
        reconciliations.reconcile(
          ReconciliationInput(
            accountId: bank,
            date: today,
            realBalance: cop(1),
          ),
        ),
        throwsA(isA<DomainException>()),
      );
      expect(await reconciliations.watchAll().first, isEmpty);
      expect(await balance(bank), cop(1000000));
    });

    test('tarjeta contra el extracto; eliminar el ajuste se nota', () async {
      final r = await reconciliations.reconcile(
        ReconciliationInput(
          accountId: visa,
          date: today,
          realBalance: cop(-230000),
          reason: 'Intereses',
        ),
      );
      expect(await balance(visa), cop(-230000));
      await ledger.delete(r.adjustmentId!);
      final list = await reconciliations.watchAll().first;
      expect(list.single.adjustmentDeleted, isTrue);
    });
  });
}

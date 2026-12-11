import 'dart:math';

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/categories/category.dart';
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
  late DriftCategoryRepository categories;
  late DriftLedgerRepository ledger;

  late String efectivo;
  late String bancolombia;
  late String food;
  late String salary;

  Future<Money> balance(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  Future<CurrencyTotals> totals() async =>
      BalanceCalculator.summarize(await accounts.watchBalances().first).single;

  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    categories = DriftCategoryRepository(db);
    ledger = DriftLedgerRepository(db);

    final all = await accounts.watchBalances().first;
    efectivo = all.single.account.id;
    bancolombia = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: today,
      ),
    );
    final cats = await categories.watchAll().first;
    food = cats.firstWhere((c) => c.name == 'Alimentación').id;
    salary = cats.firstWhere((c) => c.name == 'Trabajo').id;
  });

  tearDown(() => db.close());

  group('Datos iniciales', () {
    test('existe la cuenta Efectivo en COP con saldo 0', () async {
      final b = (await accounts.watchBalances().first).firstWhere(
        (b) => b.account.id == efectivo,
      );
      expect(b.account.name, 'Efectivo');
      expect(b.account.kind, AccountKind.cash);
      expect(b.balance, cop(0));
    });

    test('existen categorías de gasto (incluida Ahorro) e ingreso', () async {
      final cats = await categories.watchAll().first;
      expect(
        cats.where((c) => c.kind == CategoryKind.expense).map((c) => c.name),
        contains('Ahorro'),
      );
      expect(cats.where((c) => c.kind == CategoryKind.income), isNotEmpty);
    });
  });

  group('Reglas del punto 46 sobre la base de datos real', () {
    test('gasto: \$1.000.000 − \$100.000 = \$900.000', () async {
      await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(100000),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      expect(await balance(bancolombia), cop(900000));
    });

    test('ingreso: \$1.000.000 + \$200.000 = \$1.200.000', () async {
      await ledger.record(
        IncomeDraft(
          date: today,
          amount: cop(200000),
          accountId: bancolombia,
          categoryId: salary,
        ),
      );
      expect(await balance(bancolombia), cop(1200000));
    });

    test(
      'transferencia: Bancolombia → Efectivo \$100.000, total sin cambio',
      () async {
        await ledger.record(
          TransferDraft(
            date: today,
            amount: cop(100000),
            fromAccountId: bancolombia,
            toAccountId: efectivo,
          ),
        );
        expect(await balance(bancolombia), cop(900000));
        expect(await balance(efectivo), cop(100000));
        expect((await totals()).available, cop(1000000));
        final tx = (await ledger.watchTransactions().first).single;
        expect(tx.effect, cop(0), reason: 'no es ingreso ni gasto');
        expect(tx.categoryId, isNull);
      },
    );

    test('compra con tarjeta: disponible sin cambio, deuda +\$500.000', () async {
      // Las tarjetas se crean desde la interfaz en la Fase 3; aquí se insertan
      // directamente para verificar ya la regla del resumen.
      await db
          .into(db.accountTable)
          .insert(
            AccountTableCompanion.insert(
              id: 'visa',
              name: 'Visa',
              kind: AccountKind.creditCard,
              currencyCode: 'COP',
              openingDate: today,
            ),
          );
      await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(500000),
          accountId: 'visa',
          categoryId: food,
        ),
      );
      final t = await totals();
      expect(t.available, cop(1000000));
      expect(t.debt, cop(500000));
    });
  });

  group('Edición (punto 44): los saldos se recalculan solos', () {
    test('gasto de \$500.000 corregido a \$50.000', () async {
      final id = await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(500000),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      expect(await balance(bancolombia), cop(500000));
      await ledger.update(
        id,
        ExpenseDraft(
          date: today,
          amount: cop(50000),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      expect(await balance(bancolombia), cop(950000));
      expect(await count('entries'), 1, reason: 'no quedan partidas viejas');
    });

    test('cambiar la cuenta mueve el efecto de una cuenta a otra', () async {
      final id = await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(8000),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      await fundCash(db);
      await ledger.update(
        id,
        ExpenseDraft(
          date: today,
          amount: cop(8000),
          accountId: efectivo,
          categoryId: food,
        ),
      );
      expect(await balance(bancolombia), cop(1000000));
      expect(await balance(efectivo), cop(92000));
    });

    test('cambiar el tipo de gasto a transferencia', () async {
      final id = await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(100000),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      await ledger.update(
        id,
        TransferDraft(
          date: today,
          amount: cop(100000),
          fromAccountId: bancolombia,
          toAccountId: efectivo,
        ),
      );
      expect((await totals()).available, cop(1000000));
      final tx = (await ledger.watchTransactions().first).single;
      expect(tx.type, TransactionType.transfer);
      expect(tx.categoryId, isNull);
    });

    test('una edición inválida no cambia nada (todo o nada)', () async {
      final id = await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(100000),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      await expectLater(
        ledger.update(
          id,
          ExpenseDraft(
            date: today,
            amount: cop(100000),
            accountId: bancolombia,
            categoryId: salary,
          ),
        ),
        throwsA(isA<DomainException>()),
      );
      expect(await balance(bancolombia), cop(900000));
      final tx = (await ledger.watchTransactions().first).single;
      expect(tx.categoryId, food);
    });
  });

  group('Eliminación', () {
    test('eliminar restablece el saldo y "Deshacer" lo recupera', () async {
      final id = await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(100000),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      await ledger.delete(id);
      expect(await balance(bancolombia), cop(1000000));
      expect(await ledger.watchTransactions().first, isEmpty);

      await ledger.undoDelete(id);
      expect(await balance(bancolombia), cop(900000));
    });

    test('una operación rechazada no deja registros a medias', () async {
      await expectLater(
        ledger.record(
          TransferDraft(
            date: today,
            amount: cop(1),
            fromAccountId: efectivo,
            toAccountId: efectivo,
          ),
        ),
        throwsA(isA<DomainException>()),
      );
      expect(await count('transactions'), 0);
      expect(await count('entries'), 0);
    });
  });

  group('Cuentas', () {
    test(
      'una cuenta con movimientos no se elimina; se archiva y sigue contando',
      () async {
        await ledger.record(
          IncomeDraft(
            date: today,
            amount: cop(5000),
            accountId: efectivo,
            categoryId: salary,
          ),
        );
        await expectLater(
          accounts.deleteIfUnused(efectivo),
          throwsA(isA<DomainException>()),
        );

        await accounts.setArchived(efectivo, archived: true);
        expect((await totals()).available, cop(1005000));
        await expectLater(
          ledger.record(
            ExpenseDraft(
              date: today,
              amount: cop(1),
              accountId: efectivo,
              categoryId: food,
            ),
          ),
          throwsA(isA<DomainException>()),
          reason: 'no se usa en movimientos nuevos',
        );
      },
    );

    test('una cuenta sin movimientos sí se puede eliminar', () async {
      await accounts.deleteIfUnused(bancolombia);
      expect(
        (await accounts.watchBalances().first).map((b) => b.account.id),
        isNot(contains(bancolombia)),
      );
    });

    test('nombres únicos (sin distinguir mayúsculas)', () async {
      await expectLater(
        accounts.create(
          AccountInput(
            name: '  bancolombia ',
            kind: AccountKind.savings,
            currencyCode: 'COP',
            openingBalance: cop(0),
            openingDate: today,
          ),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('no se cambia la moneda de una cuenta con movimientos', () async {
      await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(1),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      await expectLater(
        accounts.update(
          bancolombia,
          AccountInput(
            name: 'Bancolombia',
            kind: AccountKind.bank,
            currencyCode: 'USD',
            openingBalance: Money.major(0, 'USD'),
            openingDate: today,
          ),
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('corregir el saldo inicial recalcula el saldo actual', () async {
      await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(100000),
          accountId: bancolombia,
          categoryId: food,
        ),
      );
      await accounts.update(
        bancolombia,
        AccountInput(
          name: 'Bancolombia',
          kind: AccountKind.bank,
          currencyCode: 'COP',
          openingBalance: cop(2000000),
          openingDate: today,
        ),
      );
      expect(await balance(bancolombia), cop(1900000));
    });
  });

  group('Categorías', () {
    test(
      'una categoría usada no se elimina ni cambia de tipo; se desactiva',
      () async {
        await fundCash(db);
        await ledger.record(
          ExpenseDraft(
            date: today,
            amount: cop(1),
            accountId: efectivo,
            categoryId: food,
          ),
        );
        await expectLater(
          categories.deleteIfUnused(food),
          throwsA(isA<DomainException>()),
        );
        await expectLater(
          categories.update(
            food,
            const CategoryInput(
              name: 'Alimentación',
              kind: CategoryKind.income,
              emoji: '🍽️',
            ),
          ),
          throwsA(isA<DomainException>()),
        );
        await categories.setArchived(food, archived: true);
        final tx = (await ledger.watchTransactions().first).single;
        expect(
          tx.categoryName,
          'Alimentación',
          reason: 'el historial no se rompe',
        );
      },
    );

    test('crear categoría nueva y evitar duplicados', () async {
      await categories.create(
        const CategoryInput(
          name: 'Mascotas',
          kind: CategoryKind.expense,
          emoji: '🐶',
        ),
      );
      await expectLater(
        categories.create(
          const CategoryInput(
            name: 'mascotas',
            kind: CategoryKind.expense,
            emoji: '🐱',
          ),
        ),
        throwsA(isA<DomainException>()),
      );
    });
  });

  test('el saldo calculado en SQL coincide con BalanceCalculator (200 operaciones aleatorias)', () async {
    final rnd = Random(42);
    final ids = [efectivo, bancolombia];
    for (var i = 0; i < 200; i++) {
      final amount = cop(1 + rnd.nextInt(50000));
      final draft = switch (rnd.nextInt(3)) {
        0 => IncomeDraft(
          date: today,
          amount: amount,
          accountId: ids[rnd.nextInt(2)],
          categoryId: salary,
        ),
        1 => ExpenseDraft(
          date: today,
          amount: amount,
          accountId: ids[rnd.nextInt(2)],
          categoryId: food,
        ),
        _ => TransferDraft(
          date: today,
          amount: amount,
          fromAccountId: ids[i % 2],
          toAccountId: ids[(i + 1) % 2],
        ),
      };
      final id = await ledger.record(draft);
      if (rnd.nextInt(10) == 0) await ledger.delete(id);
    }

    final sqlBalances = await accounts.watchBalances().first;
    final entryRows = await db
        .customSelect(
          'SELECT e.account_id, e.amount FROM entries e '
          'JOIN transactions t ON t.id = e.transaction_id WHERE t.deleted_at IS NULL',
        )
        .get();
    final entries = [
      for (final r in entryRows)
        Entry(
          accountId: r.read<String>('account_id'),
          amount: Money(r.read<int>('amount'), 'COP'),
        ),
    ];
    for (final b in sqlBalances) {
      expect(b.balance, BalanceCalculator.balanceOf(b.account, entries));
    }
  });
}

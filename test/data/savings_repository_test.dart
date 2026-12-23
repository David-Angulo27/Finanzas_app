import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);

final throwsDomain = throwsA(isA<DomainException>());

/// Aporte fijo a ahorros (D101): una transferencia entre cuentas propias que
/// espera confirmación en cada fecha.
void main() {
  late AppDatabase db;
  late DriftAccountRepository accounts;
  late DriftLedgerRepository ledger;
  late DriftRecurringRepository recurring;
  late String bank;
  late String piggy;

  Future<Money> balanceOf(String id) async =>
      (await accounts.watchBalances().first)
          .firstWhere((b) => b.account.id == id)
          .balance;

  Future<Money> netWorth() async =>
      BalanceCalculator.summarize(await accounts.watchBalances().first)
          .single
          .netWorth;

  Future<RecurringRule> ruleOf(String id) async =>
      (await recurring.watchRules().first).firstWhere((r) => r.id == id);

  RecurringInput savings({
    RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
    LocalDate? first,
  }) => RecurringInput.savings(
    amount: cop(100000),
    fromAccountId: bank,
    toAccountId: piggy,
    name: 'Fondo de emergencia',
    frequency: frequency,
    firstDate: first ?? d(2027, 1, 15),
  );

  setUp(() async {
    db = createTestDatabase();
    accounts = DriftAccountRepository(db);
    ledger = DriftLedgerRepository(db);
    recurring = DriftRecurringRepository(db, ledger);
    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(500000),
        openingDate: d(2027, 1, 1),
      ),
    );
    piggy = await accounts.create(
      AccountInput(
        name: 'Ahorros',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(0),
        openingDate: d(2027, 1, 1),
      ),
    );
  });

  tearDown(() => db.close());

  test('mientras espera no mueve nada; al confirmarlo es una transferencia '
      'que no cambia el patrimonio', () async {
    final before = await netWorth();
    final id = await recurring.create(savings(), today: d(2027, 1, 20));
    final rule = await ruleOf(id);
    expect(rule.isSavings, isTrue);
    expect(rule.isAutomatic, isFalse);
    expect(
      RecurrenceRules.pending([rule], d(2027, 1, 20)).single.date,
      d(2027, 1, 15),
    );
    // Pendiente: ningún saldo cambia, ni con el registro automático.
    expect(await recurring.generateAutomatic(d(2027, 1, 20)), 0);
    expect(await balanceOf(bank), cop(500000));
    expect(await balanceOf(piggy), cop(0));

    final txId = await recurring.confirm(id, d(2027, 1, 15));

    expect(await balanceOf(bank), cop(400000));
    expect(await balanceOf(piggy), cop(100000));
    expect(await netWorth(), before);
    final tx = (await ledger.watchTransactions().first).single;
    expect(tx.id, txId);
    expect(tx.isSavings, isTrue);
    expect((await ruleOf(id)).nextDate, d(2027, 2, 15));

    final history = await recurring.watchHistory(id).first;
    expect(history.single.status, OccurrenceStatus.confirmed);
    expect(history.single.date, d(2027, 1, 15));
    expect(history.single.transactionId, txId);
    expect(history.single.amount, cop(100000));
  });

  test('se puede cambiar la cantidad antes de confirmar', () async {
    final id = await recurring.create(savings());
    await recurring.confirm(id, d(2027, 1, 15), amount: cop(80000));
    expect(await balanceOf(bank), cop(420000));
    expect(await balanceOf(piggy), cop(80000));
    expect((await recurring.watchHistory(id).first).single.amount, cop(80000));
  });

  test('una fecha se confirma una sola vez', () async {
    final id = await recurring.create(savings());
    await recurring.confirm(id, d(2027, 1, 15));
    await expectLater(recurring.confirm(id, d(2027, 1, 15)), throwsDomain);
    await expectLater(recurring.skip(id, d(2027, 1, 15)), throwsDomain);
    expect(await ledger.watchTransactions().first, hasLength(1));
    expect(await balanceOf(piggy), cop(100000));
    expect(await recurring.watchHistory(id).first, hasLength(1));
  });

  test('omitir no mueve dinero y queda en el historial', () async {
    final id = await recurring.create(savings());
    await recurring.skip(id, d(2027, 1, 15));
    await recurring.confirm(id, d(2027, 2, 15));

    expect(await balanceOf(bank), cop(400000));
    expect(await ledger.watchTransactions().first, hasLength(1));
    final history = await recurring.watchHistory(id).first;
    expect(history.map((o) => o.status), [
      OccurrenceStatus.confirmed,
      OccurrenceStatus.skipped,
    ]);
    expect(history.last.transactionId, equals(null));
    expect(history.last.amount, equals(null));
  });

  test('quincenal: el 15 y el último día de cada mes', () async {
    final id = await recurring.create(
      savings(frequency: RecurrenceFrequency.semimonthly, first: d(2027, 2, 3)),
    );
    expect((await ruleOf(id)).nextDate, d(2027, 2, 15));
    await recurring.confirm(id, d(2027, 2, 15));
    expect((await ruleOf(id)).nextDate, d(2027, 2, 28));
    await recurring.confirm(id, d(2027, 2, 28));
    expect((await ruleOf(id)).nextDate, d(2027, 3, 15));
    expect(await balanceOf(piggy), cop(200000));
  });

  test('nunca automático, siempre transferencia, con nombre', () async {
    final base = savings();
    RecurringInput copy({
      bool automatic = false,
      String? name = 'Viaje',
      RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
    }) => RecurringInput(
      type: base.type,
      amount: base.amount,
      accountId: base.accountId,
      toAccountId: base.toAccountId,
      description: name,
      frequency: frequency,
      startDate: base.startDate,
      isAutomatic: automatic,
      isSavings: true,
    );
    await expectLater(recurring.create(copy(automatic: true)), throwsDomain);
    await expectLater(recurring.create(copy(name: '  ')), throwsDomain);
    await expectLater(
      recurring.create(copy(frequency: RecurrenceFrequency.yearly)),
      throwsDomain,
    );
    expect(await recurring.watchRules().first, isEmpty);
  });

  test('terminar conserva lo ahorrado y el historial; lo pendiente se '
      'descarta', () async {
    final id = await recurring.create(savings());
    await recurring.confirm(id, d(2027, 1, 15));
    await recurring.skip(id, d(2027, 2, 15));

    await expectLater(recurring.delete(id), throwsDomain);
    await recurring.finish(id);

    final rule = await ruleOf(id);
    expect(rule.isFinished, isTrue);
    expect(RecurrenceRules.pending([rule], d(2027, 6, 1)), isEmpty);
    expect(await recurring.watchHistory(id).first, hasLength(2));
    expect((await ledger.watchTransactions().first).single.isSavings, isTrue);
    expect(await balanceOf(piggy), cop(100000));
  });

  test('terminar uno que nunca se usó lo elimina', () async {
    final id = await recurring.create(savings());
    await recurring.finish(id);
    expect(await recurring.watchRules().first, isEmpty);
  });

  test('pausar y reanudar no crea pendientes del tiempo en pausa', () async {
    final id = await recurring.create(savings());
    await recurring.setPaused(id, paused: true, today: d(2027, 1, 10));
    expect(RecurrenceRules.pending([await ruleOf(id)], d(2027, 4, 1)), isEmpty);
    await recurring.setPaused(id, paused: false, today: d(2027, 4, 1));
    expect((await ruleOf(id)).nextDate, d(2027, 4, 15));
  });
}

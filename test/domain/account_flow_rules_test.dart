import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/account_flow.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/reconciliation/reconciliation.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int m, int day) => LocalDate(2026, m, day);
final nov = YearMonth(2026, 11);

TransactionLine line(
  String account,
  int amount, {
  bool card = false,
  bool person = false,
  String currency = 'COP',
}) => TransactionLine(
  accountId: account,
  accountName: account,
  amount: Money.major(amount, currency),
  isCreditCard: card,
  isPersonDebt: person,
);

var _n = 0;
TransactionView tx(
  TransactionType type,
  LocalDate date,
  List<TransactionLine> lines,
) => TransactionView(id: 't${_n++}', type: type, date: date, lines: lines);

/// Lo que puede tocar una cuenta de banco en un mes.
final txs = [
  tx(TransactionType.income, d(11, 1), [line('banco', 3000000)]),
  tx(TransactionType.expense, d(11, 3), [line('banco', -200000)]),
  // Cena de 120.000 entre 3 que pagué desde el banco: mi gasto es 40.000.
  tx(TransactionType.sharedExpense, d(11, 4), [
    line('banco', -120000),
    line('juan', 40000, person: true),
    line('ana', 40000, person: true),
  ]),
  // Devolución de parte del mercado, al banco.
  tx(TransactionType.refund, d(11, 5), [line('banco', 50000)]),
  tx(TransactionType.transfer, d(11, 6), [
    line('banco', -500000),
    line('nequi', 500000),
  ]),
  tx(TransactionType.transfer, d(11, 7), [
    line('nequi', -100000),
    line('banco', 100000),
  ]),
  tx(TransactionType.cardPayment, d(11, 8), [
    line('banco', -300000),
    line('visa', 300000, card: true),
  ]),
  // Cuota de 600.000: 500.000 de capital, 100.000 de intereses y seguro.
  tx(TransactionType.bankLoanPayment, d(11, 9), [
    line('banco', -600000),
    line('prestamo', 500000),
  ]),
  tx(TransactionType.adjustment, d(11, 10), [line('banco', -15000)]),
  // Compra con la tarjeta de crédito: no toca el banco.
  tx(TransactionType.expense, d(11, 11), [line('visa', -80000, card: true)]),
  // Otro mes.
  tx(TransactionType.income, d(10, 30), [line('banco', 1000000)]),
  tx(TransactionType.expense, d(12, 1), [line('banco', -70000)]),
];

void main() {
  AccountMonthFlow bankFlow([Iterable<TransactionView>? from]) =>
      AccountFlowRules.monthOf(
        from ?? txs,
        accountId: 'banco',
        currencyCode: 'COP',
        month: nov,
      );

  test('entró y salió: todas las partidas de la cuenta en el mes', () {
    final flow = bankFlow();
    // 3.000.000 + 50.000 + 100.000
    expect(flow.inflow, cop(3150000));
    // 200.000 + 120.000 + 500.000 + 300.000 + 600.000 + 15.000
    expect(flow.outflow, cop(1735000));
    expect(flow.net, cop(1415000));
  });

  test('ingresos y gastos, con las reglas de Informes', () {
    final flow = bankFlow();
    expect(flow.income, cop(3000000));
    // 200.000 + mi parte de la cena 40.000 − devolución 50.000 + intereses
    // 100.000. Transferencias, pago de tarjeta, capital y ajuste no cuentan.
    expect(flow.spending, cop(290000));
  });

  test('cuadra con el saldo derivado de las partidas', () {
    final account = Account(
      id: 'banco',
      name: 'Banco',
      kind: AccountKind.bank,
      currencyCode: 'COP',
      openingBalance: cop(800000),
      openingDate: d(1, 1),
    );
    final entries = [
      for (final t in txs)
        for (final l in t.lines)
          (
            date: t.date,
            entry: Entry(accountId: l.accountId, amount: l.amount),
          ),
    ];
    final start = ReconciliationRules.balanceAt(account, entries, d(10, 31));
    final end = ReconciliationRules.balanceAt(account, entries, d(11, 30));
    expect(start + bankFlow().net, end);
  });

  test('otra cuenta, otro mes o un mes vacío no se cuentan', () {
    final nequi = AccountFlowRules.monthOf(
      txs,
      accountId: 'nequi',
      currencyCode: 'COP',
      month: nov,
    );
    expect(nequi.inflow, cop(500000));
    expect(nequi.outflow, cop(100000));
    expect(nequi.income, cop(0));
    expect(nequi.spending, cop(0));

    final empty = AccountFlowRules.monthOf(
      txs,
      accountId: 'banco',
      currencyCode: 'COP',
      month: YearMonth(2026, 9),
    );
    expect(empty.inflow, cop(0));
    expect(empty.outflow, cop(0));
  });

  test('nunca mezcla monedas', () {
    final flow = bankFlow([
      ...txs,
      tx(TransactionType.income, d(11, 15), [
        line('banco', 100, currency: 'USD'),
      ]),
    ]);
    expect(flow.inflow, cop(3150000));
    expect(flow.income, cop(3000000));
  });

  test('filtros: entradas, salidas y solo lo que toca la cuenta', () {
    List<TransactionType> types(AccountMovementFilter f) => [
      for (final t in txs)
        if (nov.contains(t.date) && AccountFlowRules.matches(t, 'banco', f))
          t.type,
    ];
    expect(types(AccountMovementFilter.all), hasLength(9));
    expect(types(AccountMovementFilter.inflow), [
      TransactionType.income,
      TransactionType.refund,
      TransactionType.transfer,
    ]);
    expect(types(AccountMovementFilter.outflow), hasLength(6));
    expect(
      AccountFlowRules.movementOf(txs[9], 'banco'),
      isNull,
      reason: 'la compra con tarjeta no toca el banco',
    );
  });
}

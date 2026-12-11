import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/today/today_spending.dart';
import 'package:flutter_test/flutter_test.dart';

final today = LocalDate(2026, 12, 10);

Money cop(int major) => Money(major * 100, 'COP');

TransactionView tx(
  Money amount, {
  TransactionType type = TransactionType.expense,
  LocalDate? date,
  String? description,
  String? category,
  Money? refunded,
  List<SharedPart>? parts,
}) => TransactionView(
  id: '$type$amount',
  type: type,
  date: date ?? today,
  description: description,
  categoryName: category,
  refunded: refunded,
  sharedParts: parts,
  lines: [
    TransactionLine(accountId: 'a', accountName: 'Efectivo', amount: amount),
  ],
);

TodaySpending of(List<TransactionView> transactions) =>
    TodaySpending.of(transactions, today, mainCurrency: 'COP');

void main() {
  test('solo los gastos de hoy, en el orden en que vienen', () {
    final spending = of([
      tx(cop(-8500), description: 'Bus'),
      tx(cop(-22000), category: 'Comida'),
      tx(cop(-9000), date: today.addDays(-1)),
      tx(cop(-9000), date: today.addDays(1)),
    ]);
    expect(spending.expenses.map((e) => e.name), ['Bus', 'Comida']);
    expect(spending.totals, [cop(30500)]);
  });

  test('un ingreso, un ajuste o una transferencia no son gastos', () {
    final spending = of([
      tx(cop(50000), type: TransactionType.income),
      tx(cop(-50000), type: TransactionType.adjustment),
      tx(cop(-50000), type: TransactionType.transfer),
      tx(cop(-50000), type: TransactionType.cardPayment),
      tx(cop(-50000), type: TransactionType.loan),
    ]);
    expect(spending.isEmpty, isTrue);
    expect(spending.totals, [cop(0)]);
  });

  test('lo devuelto resta de su gasto, y no es una fila aparte', () {
    final spending = of([
      tx(cop(20000), type: TransactionType.refund),
      tx(cop(-50000), description: 'Zapatos', refunded: cop(20000)),
      tx(cop(-15000), description: 'Libro', refunded: cop(15000)),
    ]);
    expect(spending.expenses.map((e) => e.name), ['Zapatos']);
    expect(spending.totals, [cop(30000)]);
  });

  test('en un gasto compartido solo cuenta mi parte', () {
    final spending = of([
      TransactionView(
        id: 'compartido',
        type: TransactionType.sharedExpense,
        date: today,
        description: 'Pizza',
        sharedParts: [
          SharedPart(share: cop(20000), isPayer: true),
          SharedPart(share: cop(40000), personId: 'p', debtId: 'deuda'),
        ],
        lines: [
          TransactionLine(
            accountId: 'a',
            accountName: 'Efectivo',
            amount: cop(-60000),
          ),
          TransactionLine(
            accountId: 'deuda',
            accountName: 'Ana',
            amount: cop(40000),
            isPersonDebt: true,
          ),
        ],
      ),
    ]);
    expect(spending.expenses.single.amount, cop(20000));
    expect(spending.totals, [cop(20000)]);
  });

  test('nunca suma monedas distintas: la principal va primero', () {
    final spending = of([
      tx(const Money(-1250, 'USD')),
      tx(cop(-30000)),
      tx(const Money(-250, 'USD')),
    ]);
    expect(spending.totals, [cop(30000), const Money(1500, 'USD')]);
    expect(of([tx(const Money(-1250, 'USD'))]).totals, [
      const Money(1250, 'USD'),
    ]);
  });
}

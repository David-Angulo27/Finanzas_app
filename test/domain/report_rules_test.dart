import 'package:finanzas_app/core/date_labels.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/money/money_formatter.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/reports/reports.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int m, int day, [int y = 2026]) => LocalDate(y, m, day);
final today = d(11, 26);
final nov = YearMonth(2026, 11);
final oct = YearMonth(2026, 10);

TransactionLine line(
  String account,
  int amount, {
  bool card = false,
  bool person = false,
}) => TransactionLine(
  accountId: account,
  accountName: account,
  amount: cop(amount),
  isCreditCard: card,
  isPersonDebt: person,
);

var _n = 0;
TransactionView tx(
  TransactionType type,
  LocalDate date,
  List<TransactionLine> lines, {
  String? category,
  String? debitCardId,
}) => TransactionView(
  id: 't${_n++}',
  type: type,
  date: date,
  lines: lines,
  categoryId: category,
  categoryName: category,
  debitCardId: debitCardId,
  debitCardLabel: debitCardId == null ? null : 'Débito $debitCardId',
);

/// Un mes con todo tipo de operaciones.
final txs = [
  tx(TransactionType.income, d(11, 1), [
    line('banco', 3000000),
  ], category: 'Salario'),
  tx(TransactionType.expense, d(11, 3), [
    line('banco', -200000),
  ], category: 'Mercado'),
  tx(
    TransactionType.expense,
    d(11, 5),
    [line('banco', -50000)],
    category: 'Mercado',
    debitCardId: '1234',
  ),
  tx(TransactionType.expense, d(11, 7), [
    line('visa', -400000, card: true),
  ], category: 'Ropa'),
  // Devolución parcial de la ropa, a la tarjeta.
  tx(TransactionType.refund, d(11, 9), [
    line('visa', 100000, card: true),
  ], category: 'Ropa'),
  tx(TransactionType.cardFee, d(11, 10), [
    line('visa', -30000, card: true),
  ], category: 'Cuota de manejo'),
  // Cena de 120.000 entre 3 que pagué: mi parte 40.000.
  tx(TransactionType.sharedExpense, d(11, 12), [
    line('banco', -120000),
    line('juan', 40000, person: true),
    line('ana', 40000, person: true),
  ], category: 'Restaurantes'),
  // Almuerzo que pagó Juan: le debo mi parte, 25.000.
  tx(TransactionType.sharedExpense, d(11, 14), [
    line('debo-juan', -25000, person: true),
  ], category: 'Restaurantes'),
  // Nada de esto es ingreso ni gasto.
  tx(TransactionType.transfer, d(11, 15), [
    line('banco', -100000),
    line('nequi', 100000),
  ]),
  tx(TransactionType.cardPayment, d(11, 16), [
    line('banco', -300000),
    line('visa', 300000, card: true),
  ]),
  tx(TransactionType.loan, d(11, 17), [
    line('banco', -60000),
    line('juan', 60000, person: true),
  ]),
  tx(TransactionType.adjustment, d(11, 18), [line('banco', -5000)]),
  // Mes anterior.
  tx(TransactionType.income, d(10, 1), [
    line('banco', 2800000),
  ], category: 'Salario'),
  tx(TransactionType.expense, d(10, 4), [
    line('banco', -150000),
  ], category: 'Mercado'),
  tx(TransactionType.expense, d(10, 8), [
    line('banco', -90000),
  ], category: 'Transporte'),
];

ReportPeriod month(YearMonth m) => ReportPeriod(m, m);

void main() {
  group('Períodos', () {
    test('rangos que terminan en el mes actual', () {
      expect(ReportRange.thisMonth.periodAt(today).months, [nov]);
      expect(ReportRange.last3.periodAt(today).months.map((m) => m.toIso()), [
        '2026-09',
        '2026-10',
        '2026-11',
      ]);
      expect(ReportRange.last12.periodAt(today).from, YearMonth(2025, 12));
      expect(ReportRange.thisYear.periodAt(today).months, hasLength(11));
      expect(
        ReportRange.thisMonth.periodAt(today).atLeast(6).from,
        YearMonth(2026, 6),
      );
    });
  });

  group('Ingresos y gastos (punto 27)', () {
    test('devolución resta, gasto compartido solo mi parte, movimientos '
        'entre cuentas no cuentan', () {
      final flows = ReportRules.monthlyFlows(
        txs,
        period: ReportPeriod(oct, nov),
        currencyCode: 'COP',
      );
      expect(flows.map((f) => f.month), [oct, nov]);
      expect(flows.last.income, cop(3000000));
      // 200 + 50 + 400 − 100 + 30 + 40 + 25 = 645 mil.
      expect(flows.last.expense, cop(645000));
      expect(flows.first.expense, cop(240000));
      final total = ReportRules.total(flows, 'COP');
      expect(total.income, cop(5800000));
      expect(total.net, cop(5800000 - 885000));
    });

    test('meses sin movimientos aparecen en cero; otra moneda no cuenta', () {
      final flows = ReportRules.monthlyFlows(
        [
          ...txs,
          TransactionView(
            id: 'usd',
            type: TransactionType.expense,
            date: d(11, 2),
            lines: [
              TransactionLine(
                accountId: 'usd',
                accountName: 'usd',
                amount: Money.major(-10, 'USD'),
              ),
            ],
          ),
        ],
        period: ReportRange.last3.periodAt(today),
        currencyCode: 'COP',
      );
      expect(flows.first.income, cop(0));
      expect(flows.last.expense, cop(645000));
    });
  });

  group('Desgloses', () {
    test('gastos por categoría con porcentaje, de mayor a menor', () {
      final slices = ReportRules.byCategory(
        txs,
        period: month(nov),
        currencyCode: 'COP',
      );
      expect(slices.map((s) => (s.label, s.amount)), [
        ('Ropa', cop(300000)),
        ('Mercado', cop(250000)),
        ('Restaurantes', cop(65000)),
        ('Cuota de manejo', cop(30000)),
      ]);
      expect(slices.first.percent, 47); // 300 / 645
      expect(
        ReportRules.byCategory(
          txs,
          period: month(nov),
          currencyCode: 'COP',
          income: true,
        ).single.amount,
        cop(3000000),
      );
    });

    test('dona del inicio: las 3 mayores y el resto en "Otros"', () {
      final slices = ReportRules.byCategory(
        txs,
        period: month(nov),
        currencyCode: 'COP',
      );
      // Con 4 porciones sobra una sola: se muestra tal cual.
      expect(ReportRules.topWithOthers(slices), same(slices));
      final grouped = ReportRules.topWithOthers(slices, keep: 2);
      expect(grouped.map((s) => (s.label, s.amount)), [
        ('Ropa', cop(300000)),
        ('Mercado', cop(250000)),
        ('Otros', cop(95000)), // 65 000 + 30 000
      ]);
      // 95 / 645 = 14,7 %: sale del monto, no de 10 % + 5 % redondeados.
      expect(grouped.last.percent, 15);
      expect(grouped.last.key, ReportRules.othersKey);
      expect(ReportRules.topWithOthers(const []), isEmpty);
    });

    test('una categoría devuelta por completo no aparece', () {
      final slices = ReportRules.byCategory(
        [
          tx(TransactionType.expense, d(11, 1), [
            line('banco', -100),
          ], category: 'X'),
          tx(TransactionType.refund, d(11, 2), [
            line('banco', 100),
          ], category: 'X'),
        ],
        period: month(nov),
        currencyCode: 'COP',
      );
      expect(slices, isEmpty);
    });

    test('gastos por cuenta: la débito cuenta en su banco; lo que pagaron '
        'otras personas va aparte; las tarjetas de crédito no', () {
      final slices = ReportRules.byAccount(
        txs,
        period: month(nov),
        currencyCode: 'COP',
      );
      expect(slices.map((s) => (s.label, s.amount)), [
        // 200 + 50 + 40 (mi parte de la cena; el resto me lo deben).
        ('banco', cop(290000)),
        ('Pagado por otras personas', cop(25000)),
      ]);
    });

    test('gastos por tarjeta: crédito (con devolución y cargo) y débito', () {
      final slices = ReportRules.byCard(
        txs,
        period: month(nov),
        currencyCode: 'COP',
      );
      expect(slices.map((s) => (s.label, s.amount)), [
        ('visa', cop(330000)),
        ('Débito 1234', cop(50000)),
      ]);
    });
  });

  group('Comparación de meses', () {
    test('noviembre frente a octubre, por categoría', () {
      final c = ReportRules.compareMonths(txs, month: nov, currencyCode: 'COP');
      expect(c.current.expense, cop(645000));
      expect(c.previous.expense, cop(240000));
      expect(c.changes.first.label, 'Ropa');
      expect(c.changes.first.percentChange, isNull);
      final mercado = c.changes.firstWhere((x) => x.label == 'Mercado');
      expect(mercado.difference, cop(100000));
      expect(mercado.percentChange, 67);
      final transporte = c.changes.firstWhere((x) => x.label == 'Transporte');
      expect(transporte.current, cop(0));
      expect(transporte.percentChange, -100);
    });
  });

  group('Evolución de saldo y deuda', () {
    Account account(String id, AccountKind kind, int opening, LocalDate date) =>
        Account(
          id: id,
          name: id,
          kind: kind,
          currencyCode: 'COP',
          openingBalance: cop(opening),
          openingDate: date,
        );
    final accounts = [
      account('banco', AccountKind.bank, 1000000, d(9, 15)),
      account('nequi', AccountKind.wallet, 0, d(11, 1)),
      account('visa', AccountKind.creditCard, -500000, d(9, 15)),
      account('juan', AccountKind.personReceivable, 0, d(11, 1)),
      account('ana', AccountKind.personReceivable, 0, d(11, 1)),
      account('debo-juan', AccountKind.personPayable, 0, d(11, 1)),
    ];

    test(
      'saldo disponible al cierre de cada mes (saldo inicial + partidas)',
      () {
        final points = ReportRules.balanceEvolution(
          accounts,
          txs,
          period: ReportRange.last3.periodAt(today),
          currencyCode: 'COP',
          series: BalanceSeries.available,
          today: today,
        );
        expect(points.map((p) => p.value), [
          cop(1000000),
          cop(1000000 + 2800000 - 240000),
          // + 3.000.000 − 200 − 50 − 120 − 300 (pago) − 60 (préstamo) − 5
          // (ajuste) mil; la transferencia a Nequi no cambia el total.
          cop(3560000 + 3000000 - 735000),
        ]);
      },
    );

    test('deuda: tarjeta y lo que debo a personas, en positivo', () {
      final points = ReportRules.balanceEvolution(
        accounts,
        txs,
        period: ReportPeriod(oct, nov),
        currencyCode: 'COP',
        series: BalanceSeries.debt,
        today: today,
      );
      // 500 inicial + 400 − 100 + 30 − 300 (pago) = 530; + 25 a Juan.
      expect(points.map((p) => p.value), [cop(500000), cop(555000)]);
    });

    test('los meses antes de que existiera alguna cuenta no aparecen', () {
      final points = ReportRules.balanceEvolution(
        accounts,
        txs,
        period: ReportRange.last6.periodAt(today),
        currencyCode: 'COP',
        series: BalanceSeries.available,
        today: today,
      );
      expect(points.first.month, YearMonth(2026, 9));
      expect(points, hasLength(3));
    });

    test('un movimiento con fecha futura no cuenta en el mes actual', () {
      final points = ReportRules.balanceEvolution(
        accounts,
        [
          tx(TransactionType.expense, d(11, 28), [line('banco', -1000)]),
        ],
        period: month(nov),
        currencyCode: 'COP',
        series: BalanceSeries.available,
        today: today,
      );
      expect(points.single.value, cop(1000000));
    });
  });

  test('cuotas pendientes por mes; las vencidas cuentan en el actual', () {
    final card = CardSummary(
      account: Account(
        id: 'visa',
        name: 'Visa',
        kind: AccountKind.creditCard,
        currencyCode: 'COP',
        openingBalance: cop(0),
        openingDate: d(1, 1),
      ),
      details: CardDetails(
        creditLimit: cop(5000000),
        statementDay: 30,
        dueDay: 15,
      ),
      balance: cop(-600000),
      pendingInstallments: [
        PendingInstallment(dueDate: d(10, 15), principal: cop(100000)),
        PendingInstallment(dueDate: d(11, 15), principal: cop(100000)),
        PendingInstallment(dueDate: d(12, 15), principal: cop(100000)),
        PendingInstallment(dueDate: d(12, 15, 2027), principal: cop(100000)),
      ],
    );
    final points = ReportRules.pendingInstallments(
      [card],
      currencyCode: 'COP',
      today: today,
    );
    expect(points, hasLength(12));
    expect(points.first.value, cop(200000));
    expect(points[1].value, cop(100000));
    expect(points.skip(2).every((p) => p.value.isZero), isTrue);
  });

  test('formato compacto y mes corto para gráficos', () {
    expect(MoneyFormatter.compact(cop(950)), r'$950');
    expect(MoneyFormatter.compact(cop(85000)), r'$85 mil');
    expect(MoneyFormatter.compact(cop(85900)), r'$85 mil');
    expect(MoneyFormatter.compact(cop(1250000)), r'$1,2 M');
    expect(MoneyFormatter.compact(cop(1000000)), r'$1 M');
    expect(MoneyFormatter.compact(cop(-3000000)), r'-$3 M');
    expect(MoneyFormatter.compact(cop(12500000)), r'$12 M');
    expect(MoneyFormatter.compact(cop(1500000000)), r'$1.500 M');
    expect(DateLabels.monthShort(nov), 'nov');
    expect(DateLabels.monthShort(YearMonth(2027, 1), withYear: true), 'ene 27');
  });
}

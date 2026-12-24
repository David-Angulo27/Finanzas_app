import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/domain/recurring/recurring_totals.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
Money usd(int major) => Money.major(major, 'USD');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);
final today = d(2026, 12, 1);

int _seq = 0;

RecurringRule rule(
  Money amount, {
  TransactionType type = TransactionType.expense,
  RecurringPriority priority = RecurringPriority.essential,
  RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
  bool paused = false,
  LocalDate? end,
  LocalDate? next,
}) => RecurringRule(
  id: 'r${_seq++}',
  type: type,
  amount: amount,
  accountId: 'bank',
  categoryId: 'cat',
  frequency: frequency,
  startDate: d(2026, 1, 5),
  nextDate: next ?? d(2026, 12, 5),
  endDate: end,
  isPaused: paused,
  priority: priority,
);

/// Compra a 3 cuotas de [amount], con las primeras [paid] pagadas.
InstallmentPlanView plan(
  String title,
  Money amount, {
  String card = 'Visa',
  int paid = 0,
  int day = 15,
  Money? interest,
  RecurringPriority priority = RecurringPriority.essential,
}) => InstallmentPlanView(
  id: title,
  priority: priority,
  cardId: 'card-$card',
  cardName: card,
  purchaseDate: d(2026, 11, 1),
  total: amount + amount + amount,
  description: title,
  installments: [
    for (var i = 1; i <= 3; i++)
      InstallmentView(
        id: '$title$i',
        number: i,
        dueDate: d(2026, 9 + i, day),
        principal: amount,
        isPaid: i <= paid,
        interest: interest,
      ),
  ],
);

CardSummary card(
  String name, {
  Money? debt,
  Money? fee,
  FeeFrequency frequency = FeeFrequency.monthly,
  bool archived = false,
}) => CardSummary(
  account: Account(
    id: 'card-$name',
    name: name,
    kind: AccountKind.creditCard,
    currencyCode: (fee ?? cop(0)).currencyCode,
    openingBalance: cop(0),
    openingDate: d(2026, 1, 1),
    isArchived: archived,
  ),
  details: CardDetails(
    creditLimit: cop(3000000),
    statementDay: 30,
    dueDay: 15,
    fee: fee == null
        ? null
        : HandlingFee(
            amount: fee,
            frequency: frequency,
            nextChargeDate: d(2026, 12, 30),
          ),
  ),
  balance: debt == null ? cop(0) : -debt,
  pendingInstallments: const [],
);

void main() {
  group('Frecuencias', () {
    test('veces por año', () {
      expect(RecurrenceFrequency.weekly.perYear, 52);
      expect(RecurrenceFrequency.biweekly.perYear, 26);
      expect(RecurrenceFrequency.monthly.perYear, 12);
      expect(RecurrenceFrequency.bimonthly.perYear, 6);
      expect(RecurrenceFrequency.quarterly.perYear, 4);
      expect(RecurrenceFrequency.semiannual.perYear, 2);
      expect(RecurrenceFrequency.yearly.perYear, 1);
    });
  });

  group('Totales de recurrentes', () {
    test('separa esenciales y flexibles; el total es la suma de ambos', () {
      final totals = RecurringTotalsRules.monthly(
        rules: [
          rule(cop(1500000)), // arriendo
          rule(cop(120000)), // servicios
          rule(cop(45000), priority: RecurringPriority.flexible), // streaming
          rule(cop(80000), priority: RecurringPriority.flexible), // gimnasio
        ],
        cards: const [],
      );
      final t = totals.single;
      expect(t.essential, cop(1620000));
      expect(t.flexible, cop(125000));
      expect(t.total, cop(1745000));
      expect(t.total, t.essential + t.flexible);
    });

    test('solo cuentan los gastos activos', () {
      final totals = RecurringTotalsRules.monthly(
        rules: [
          rule(cop(100000)),
          rule(cop(200000), paused: true),
          // Terminada: la próxima ocurrencia ya pasó la fecha final.
          rule(cop(300000), end: d(2026, 11, 5), next: d(2026, 12, 5)),
          rule(cop(5000000), type: TransactionType.income),
          rule(cop(400000), type: TransactionType.transfer),
          rule(cop(50000), priority: RecurringPriority.flexible, paused: true),
        ],
        cards: const [],
      );
      expect(totals.single.essential, cop(100000));
      expect(totals.single.flexible, cop(0));
    });

    test('reactivar una regla la vuelve a sumar', () {
      final paused = rule(cop(90000), paused: true);
      final active = rule(cop(90000));
      expect(
        RecurringTotalsRules.monthly(rules: [paused], cards: const []),
        isEmpty,
      );
      expect(
        RecurringTotalsRules.monthly(
          rules: [active],
          cards: const [],
        ).single.essential,
        cop(90000),
      );
    });

    test('lo no mensual se cuenta por su equivalente mensual', () {
      final totals = RecurringTotalsRules.monthly(
        rules: [
          rule(cop(12000), frequency: RecurrenceFrequency.weekly),
          rule(cop(600000), frequency: RecurrenceFrequency.yearly),
          rule(
            cop(90000),
            frequency: RecurrenceFrequency.quarterly,
            priority: RecurringPriority.flexible,
          ),
        ],
        cards: const [],
      );
      // 12.000 × 52 / 12 = 52.000 · 600.000 / 12 = 50.000
      expect(totals.single.essential, cop(102000));
      // 90.000 × 4 / 12 = 30.000
      expect(totals.single.flexible, cop(30000));
    });

    test('redondea una sola vez al centavo más cercano', () {
      // 10.000 × 52 / 12 = 43.333,333… → 43.333,33
      final totals = RecurringTotalsRules.monthly(
        rules: [rule(cop(10000), frequency: RecurrenceFrequency.weekly)],
        cards: const [],
      );
      expect(totals.single.essential, const Money(4333333, 'COP'));
    });

    test('las cuotas de manejo suman como esenciales, una vez por tarjeta', () {
      final cards = [
        card('Visa', fee: cop(30000)),
        card('Master', fee: cop(90000), frequency: FeeFrequency.quarterly),
        card('Sin cuota'),
        card('Archivada', fee: cop(25000), archived: true),
      ];
      final fees = RecurringTotalsRules.cardFees(cards);
      expect(fees.map((f) => f.cardName), ['Visa', 'Master']);
      expect(
        fees.map((f) => f.priority),
        everyElement(RecurringPriority.essential),
      );

      final totals = RecurringTotalsRules.monthly(
        rules: [
          rule(cop(1500000)),
          rule(cop(45000), priority: RecurringPriority.flexible),
        ],
        cards: cards,
      );
      // 1.500.000 + 30.000 + 90.000 / 3
      expect(totals.single.essential, cop(1560000));
      expect(totals.single.flexible, cop(45000));
      expect(totals.single.total, cop(1605000));
    });

    test('una cuota de manejo sin reglas también da totales', () {
      final totals = RecurringTotalsRules.monthly(
        rules: const [],
        cards: [card('Visa', fee: cop(30000))],
      );
      expect(totals.single.essential, cop(30000));
      expect(totals.single.flexible, cop(0));
      expect(totals.single.total, cop(30000));
    });

    test('nunca mezcla monedas', () {
      final totals = RecurringTotalsRules.monthly(
        rules: [
          rule(cop(100000)),
          rule(usd(20), priority: RecurringPriority.flexible),
        ],
        cards: [card('Amex', fee: usd(5))],
      );
      expect(totals.map((t) => t.currencyCode), ['COP', 'USD']);
      expect(totals[0].essential, cop(100000));
      expect(totals[0].flexible, cop(0));
      expect(totals[1].essential, usd(5));
      expect(totals[1].flexible, usd(20));
    });

    test('cada cuota suma como esencial o flexible, con su interés', () {
      final total = RecurringTotalsRules.monthly(
        rules: [rule(cop(100000))],
        cards: const [],
        plans: [
          plan('Televisor', cop(200000), interest: cop(7400)),
          plan('Celular', cop(90000), priority: RecurringPriority.flexible),
        ],
      ).single;
      expect(total.essential, cop(307400));
      expect(total.flexible, cop(90000));
      expect(total.installments, cop(297400));
      expect(total.total, cop(397400));
    });

    test('las cuotas en otra moneda van en su propia línea', () {
      final totals = RecurringTotalsRules.monthly(
        rules: [rule(cop(100000))],
        cards: const [],
        plans: [plan('Portátil', usd(100))],
      );
      expect(totals.map((t) => t.total), [cop(100000), usd(100)]);
      expect(totals.map((t) => t.installments), [cop(0), usd(100)]);
    });

    test('solo cuentan las compras sin terminar de tarjetas con deuda', () {
      final plans = RecurringTotalsRules.pendingPlans(
        [
          plan('Terminada', cop(1), paid: 3),
          plan('Después', cop(1), day: 20),
          plan('Primero', cop(1), day: 10),
          plan('Ya sin deuda', cop(1), card: 'Pagada'),
        ],
        [card('Visa', debt: cop(500000)), card('Pagada')],
      );
      expect(plans.map((p) => p.title), ['Primero', 'Después']);
    });

    test('sin gastos recurrentes no hay totales', () {
      expect(
        RecurringTotalsRules.monthly(
          rules: [rule(cop(5000000), type: TransactionType.income)],
          cards: [card('Sin cuota')],
        ),
        isEmpty,
      );
    });
  });

  group('Por cuenta y tarjeta (D104)', () {
    RecurringRule paid(
      Money amount, {
      String account = 'bank',
      String accountName = 'Bancolombia',
      String? cardId,
      String? cardLabel,
      RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
      TransactionType type = TransactionType.expense,
      bool paused = false,
    }) => RecurringRule(
      id: 'p${_seq++}',
      type: type,
      amount: amount,
      accountId: account,
      accountName: accountName,
      debitCardId: cardId,
      debitCardLabel: cardLabel,
      categoryId: 'cat',
      frequency: frequency,
      startDate: d(2026, 1, 5),
      nextDate: d(2026, 12, 5),
      isPaused: paused,
    );

    test('separa lo de la cuenta de lo de cada tarjeta débito', () {
      final payers = RecurringTotalsRules.byPayer(
        rules: [
          paid(cop(80000)),
          paid(cop(20000)),
          paid(cop(45000), cardId: 'deb', cardLabel: 'Débito ••1234'),
        ],
        cards: const [],
      );
      expect(payers.map((p) => (p.name, p.monthly, p.count)), [
        ('Bancolombia', cop(100000), 2),
        ('Débito ••1234', cop(45000), 1),
      ]);
      expect(payers.last.accountId, 'bank');
      expect(payers.last.debitCardId, 'deb');
    });

    test('la tarjeta de crédito suma sus recurrentes, cuota de manejo y '
        'cuotas', () {
      final payers = RecurringTotalsRules.byPayer(
        rules: [paid(cop(30000), account: 'card-Visa', accountName: 'Visa')],
        cards: [card('Visa', debt: cop(100), fee: cop(15000))],
        plans: [plan('Nevera', cop(50000))],
      );
      expect(payers.single.name, 'Visa');
      expect(payers.single.monthly, cop(95000));
      expect(payers.single.count, 3);
    });

    test('cuadra con el total de recurrentes, sin préstamos', () {
      final rules = [
        paid(cop(52000), frequency: RecurrenceFrequency.weekly),
        paid(cop(120000), frequency: RecurrenceFrequency.yearly),
        paid(cop(10000), cardId: 'deb', cardLabel: 'Débito'),
      ];
      final cards = [card('Visa', debt: cop(100), fee: cop(30000))];
      final plans = [plan('Nevera', cop(50000))];
      final total = RecurringTotalsRules.monthly(
        rules: rules,
        cards: cards,
        plans: plans,
      ).single.total;
      final sum = RecurringTotalsRules.byPayer(
        rules: rules,
        cards: cards,
        plans: plans,
      ).fold(cop(0), (a, p) => a + p.monthly);
      expect(sum, total);
    });

    test('no cuenta ingresos, transferencias ni lo pausado', () {
      expect(
        RecurringTotalsRules.byPayer(
          rules: [
            paid(cop(1000), type: TransactionType.income),
            paid(cop(1000), type: TransactionType.transfer),
            paid(cop(1000), paused: true),
          ],
          cards: const [],
        ),
        isEmpty,
      );
    });

    test('monedas distintas de la misma cuenta van aparte', () {
      final payers = RecurringTotalsRules.byPayer(
        rules: [paid(cop(1000)), paid(usd(10))],
        cards: const [],
      );
      expect(payers, hasLength(2));
    });
  });
}

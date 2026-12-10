import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/card_cycle.dart';
import 'package:finanzas_app/domain/cards/card_rules.dart';
import 'package:finanzas_app/domain/cards/installment_schedule.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);
final today = d(2026, 11, 26);

Account account(
  String id,
  AccountKind kind, {
  int opening = 0,
  String currency = 'COP',
  bool archived = false,
}) => Account(
  id: id,
  name: id,
  kind: kind,
  currencyCode: currency,
  openingBalance: Money.major(opening, currency),
  openingDate: today,
  isArchived: archived,
);

const food = Category(
  id: 'food',
  name: 'Compras',
  kind: CategoryKind.expense,
  emoji: '🛍️',
);
const fee = Category(
  id: 'fee',
  name: 'Cuota de manejo',
  kind: CategoryKind.expense,
  emoji: '💳',
);
const salary = Category(
  id: 'salary',
  name: 'Trabajo',
  kind: CategoryKind.income,
  emoji: '💼',
);

/// Libro de pruebas: aplica borradores y calcula saldos como la app.
class Ledger {
  Ledger(List<Account> list) : accounts = {for (final a in list) a.id: a};

  final Map<String, Account> accounts;
  final categories = {
    for (final c in [food, fee, salary]) c.id: c,
  };
  final entries = <Entry>[];

  /// Efecto de cada operación en ingresos/gastos (0 = ni ingreso ni gasto).
  final effects = <Money>[];

  void apply(TransactionDraft draft) {
    final e = LedgerRules.buildEntries(
      draft,
      accounts: accounts,
      categories: categories,
    );
    entries.addAll(e);
    effects.add(e.map((x) => x.amount).reduce((a, b) => a + b));
  }

  Money balance(String id) =>
      BalanceCalculator.balanceOf(accounts[id]!, entries);

  /// Totales en COP (las demás monedas nunca se mezclan).
  CurrencyTotals totals() => BalanceCalculator.summarize([
    for (final a in accounts.values) AccountBalance(a, balance(a.id)),
  ]).singleWhere((t) => t.currencyCode == 'COP');

  /// Total gastado = suma de efectos negativos.
  Money get spent =>
      effects.where((m) => m.isNegative).fold(cop(0), (s, m) => s + m).abs();
}

Matcher throwsDomain([String? contains]) => throwsA(
  isA<DomainException>().having(
    (e) => e.message,
    'message',
    contains == null ? anything : contains_(contains),
  ),
);

Matcher contains_(String s) => contains(s);

void main() {
  group('CardCycle: corte y pago', () {
    final mid = CardCycle(statementDay: 15, dueDay: 30);
    final end = CardCycle(statementDay: 30, dueDay: 15);

    test('una compra antes o el mismo día del corte entra en ese corte', () {
      expect(mid.statementFor(d(2026, 11, 10)), d(2026, 11, 15));
      expect(mid.statementFor(d(2026, 11, 15)), d(2026, 11, 15));
      expect(mid.statementFor(d(2026, 11, 16)), d(2026, 12, 15));
    });

    test('el pago vence después del corte (mismo mes o el siguiente)', () {
      expect(mid.firstDueFor(d(2026, 11, 10)), d(2026, 11, 30));
      expect(mid.firstDueFor(d(2026, 11, 16)), d(2026, 12, 30));
      expect(end.firstDueFor(d(2026, 11, 26)), d(2026, 12, 15));
      expect(end.firstDueFor(d(2026, 12, 31)), d(2027, 2, 15));
    });

    test('los días se ajustan a meses cortos y años bisiestos', () {
      expect(end.statementFor(d(2027, 2, 10)), d(2027, 2, 28));
      expect(CardCycle.clampDay(2028, 2, 31), d(2028, 2, 29));
      expect(CardCycle.clampDay(2026, 13, 31), d(2027, 1, 31));
    });

    test('sumar meses no arrastra el ajuste de un mes corto', () {
      final c = CardCycle(statementDay: 15, dueDay: 31);
      final feb = c.addMonths(d(2027, 1, 31), 1);
      expect(feb, d(2027, 2, 28));
      expect(c.addMonths(feb, 1), d(2027, 3, 31));
    });

    test('próxima fecha de pago desde hoy (hoy incluido)', () {
      expect(mid.nextDueFrom(today), d(2026, 11, 30));
      expect(end.nextDueFrom(today), d(2026, 12, 15));
      expect(CardCycle(statementDay: 10, dueDay: 26).nextDueFrom(today), today);
    });
  });

  group('InstallmentSchedule: reparto del capital', () {
    final cycle = CardCycle(statementDay: 30, dueDay: 15);

    test(r'$1.000.000 en 3 cuotas suma exacto; el residuo va al final', () {
      final s = InstallmentSchedule.build(
        total: cop(1000000),
        count: 3,
        firstDue: d(2026, 12, 15),
        cycle: cycle,
      );
      expect(s.map((i) => i.principal), [
        cop(333333),
        cop(333333),
        cop(333334),
      ]);
      expect(s.fold(cop(0), (t, i) => t + i.principal), cop(1000000));
      expect(s.map((i) => i.dueDate), [
        d(2026, 12, 15),
        d(2027, 1, 15),
        d(2027, 2, 15),
      ]);
      expect(s.map((i) => i.number), [1, 2, 3]);
    });

    test('nunca pierde centavos, en ninguna moneda ni número de cuotas', () {
      for (final total in [
        const Money(100000001, 'COP'),
        const Money(10000, 'USD'),
        const Money(99999, 'EUR'),
        cop(1234567),
      ]) {
        for (final n in [1, 2, 3, 7, 12, 36, 48]) {
          final s = InstallmentSchedule.build(
            total: total,
            count: n,
            firstDue: d(2026, 12, 15),
            cycle: cycle,
          );
          expect(s, hasLength(n));
          expect(
            s.fold(Money.zero(total.currencyCode), (t, i) => t + i.principal),
            total,
          );
          expect(s.every((i) => i.principal.isPositive), isTrue);
        }
      }
    });

    test(r'USD se reparte al centavo: $100,00 / 3', () {
      final s = InstallmentSchedule.build(
        total: const Money(10000, 'USD'),
        count: 3,
        firstDue: d(2026, 12, 15),
        cycle: cycle,
      );
      expect(s.map((i) => i.principal.minor), [3333, 3333, 3334]);
    });

    test('rechaza cuotas fuera de rango o valores demasiado pequeños', () {
      List<ScheduledInstallment> build(Money total, int n) =>
          InstallmentSchedule.build(
            total: total,
            count: n,
            firstDue: d(2026, 12, 15),
            cycle: cycle,
          );
      expect(() => build(cop(1000), 0), throwsDomain());
      expect(() => build(cop(1000), 73), throwsDomain());
      expect(() => build(cop(0), 2), throwsDomain());
      expect(() => build(cop(2), 3), throwsDomain('demasiado pequeño'));
    });
  });

  group('Reglas de tarjeta en el libro (punto 46)', () {
    late Ledger ledger;

    setUp(() {
      ledger = Ledger([
        account('bank', AccountKind.bank, opening: 1000000),
        account('cash', AccountKind.cash, opening: 100000),
        account('card', AccountKind.creditCard),
        account('card2', AccountKind.creditCard),
        account('lent', AccountKind.personReceivable, opening: 50000),
        account('usd', AccountKind.bank, currency: 'USD', opening: 100),
      ]);
    });

    test('compra con tarjeta: deuda +500.000, disponible sin cambio; '
        'pago: cuenta −500.000, deuda −500.000, el gasto no se duplica', () {
      final before = ledger.totals().available;

      ledger.apply(
        ExpenseDraft(
          date: today,
          amount: cop(500000),
          accountId: 'card',
          categoryId: food.id,
        ),
      );
      expect(ledger.totals().available, before);
      expect(ledger.totals().debt, cop(500000));

      ledger.apply(
        CardPaymentDraft(
          date: today,
          amount: cop(500000),
          fromAccountId: 'bank',
          cardId: 'card',
        ),
      );
      expect(ledger.balance('bank'), cop(500000));
      expect(ledger.totals().debt, cop(0));
      expect(ledger.totals().available, before - cop(500000));
      expect(ledger.effects.last, cop(0), reason: 'el pago no es un gasto');
      expect(ledger.spent, cop(500000), reason: 'gasto contado una sola vez');
    });

    test('compra a 12 cuotas: la deuda sube por el total desde el día '
        'de la compra', () {
      ledger.apply(
        ExpenseDraft(
          date: today,
          amount: cop(1200000),
          accountId: 'card',
          categoryId: food.id,
          installments: 12,
        ),
      );
      expect(ledger.totals().debt, cop(1200000));
      expect(ledger.spent, cop(1200000));
    });

    test('solo se difiere a cuotas con tarjeta, y entre 1 y 72', () {
      ExpenseDraft draft(String account, int n) => ExpenseDraft(
        date: today,
        amount: cop(10000),
        accountId: account,
        categoryId: food.id,
        installments: n,
      );
      expect(() => ledger.apply(draft('bank', 3)), throwsDomain('tarjeta'));
      expect(() => ledger.apply(draft('card', 0)), throwsDomain());
      expect(() => ledger.apply(draft('card', 73)), throwsDomain());
      expect(ledger.entries, isEmpty);
    });

    test('cuota de manejo: es un gasto y aumenta la deuda, no toca el '
        'disponible', () {
      final before = ledger.totals().available;
      ledger.apply(
        CardFeeDraft(
          date: today,
          amount: cop(30000),
          cardId: 'card',
          categoryId: fee.id,
        ),
      );
      expect(ledger.totals().debt, cop(30000));
      expect(ledger.totals().available, before);
      expect(ledger.effects.single, cop(-30000));
    });

    test('un cargo de tarjeta exige tarjeta y categoría de gasto', () {
      expect(
        () => ledger.apply(
          CardFeeDraft(
            date: today,
            amount: cop(30000),
            cardId: 'bank',
            categoryId: fee.id,
          ),
        ),
        throwsDomain('no es una tarjeta'),
      );
      expect(
        () => ledger.apply(
          CardFeeDraft(
            date: today,
            amount: cop(30000),
            cardId: 'card',
            categoryId: salary.id,
          ),
        ),
        throwsDomain(),
      );
    });

    test('la tarjeta se paga desde dinero disponible, nunca desde otra '
        'tarjeta ni desde "me deben"', () {
      CardPaymentDraft pay(String from, String to) => CardPaymentDraft(
        date: today,
        amount: cop(10000),
        fromAccountId: from,
        cardId: to,
      );
      expect(() => ledger.apply(pay('card2', 'card')), throwsDomain());
      expect(() => ledger.apply(pay('lent', 'card')), throwsDomain());
      expect(() => ledger.apply(pay('bank', 'cash')), throwsDomain('tarjeta'));
      expect(ledger.entries, isEmpty);
    });

    test('no se paga una tarjeta en COP desde una cuenta en USD', () {
      expect(
        () => ledger.apply(
          CardPaymentDraft(
            date: today,
            amount: const Money(1000, 'USD'),
            fromAccountId: 'usd',
            cardId: 'card',
          ),
        ),
        throwsDomain('tasa de cambio'),
      );
    });

    test('una tarjeta pagada de más tiene saldo a favor: ni deuda negativa '
        'ni dinero disponible', () {
      ledger.apply(
        CardPaymentDraft(
          date: today,
          amount: cop(50000),
          fromAccountId: 'cash',
          cardId: 'card',
        ),
      );
      final t = ledger.totals();
      expect(t.debt, cop(0));
      expect(t.available, cop(1050000));
      expect(t.receivable, cop(100000)); // 50.000 prestados + 50.000 a favor
      expect(t.netWorth, cop(1150000));
    });

    test('una tarjeta archivada no recibe operaciones nuevas', () {
      ledger.accounts['card'] = account(
        'card',
        AccountKind.creditCard,
        archived: true,
      );
      expect(
        () => ledger.apply(
          ExpenseDraft(
            date: today,
            amount: cop(1000),
            accountId: 'card',
            categoryId: food.id,
          ),
        ),
        throwsDomain('archivada'),
      );
    });
  });

  group('CardSummary: deuda, cupo y pago sugerido', () {
    CardSummary summary(int balance, {List<PendingInstallment>? pending}) =>
        CardSummary(
          account: account('card', AccountKind.creditCard),
          details: CardDetails(
            creditLimit: cop(2000000),
            statementDay: 30,
            dueDay: 15,
          ),
          balance: cop(balance),
          pendingInstallments: pending ?? const [],
        );

    final pending = [
      PendingInstallment(dueDate: d(2026, 12, 15), principal: cop(100000)),
      PendingInstallment(dueDate: d(2027, 1, 15), principal: cop(100000)),
      PendingInstallment(dueDate: d(2027, 2, 15), principal: cop(100000)),
    ];

    test('cupo disponible = cupo − deuda', () {
      final s = summary(-800000, pending: pending);
      expect(s.debt, cop(800000));
      expect(s.availableCredit, cop(1200000));
      expect(s.isOverLimit, isFalse);
    });

    test('pago sugerido = deuda − cuotas que vencen después del próximo '
        'pago', () {
      final s = summary(-800000, pending: pending);
      expect(s.nextDue(today), d(2026, 12, 15));
      expect(s.installmentsDueBy(d(2026, 12, 15)), cop(100000));
      expect(s.pendingPrincipal, cop(300000));
      expect(s.suggestedPayment(today), cop(600000));
    });

    test('superar el cupo se detecta', () {
      final s = summary(-2100000);
      expect(s.availableCredit, cop(-100000));
      expect(s.isOverLimit, isTrue);
    });

    test('saldo a favor: deuda cero y nada que pagar', () {
      final s = summary(50000);
      expect(s.debt, cop(0));
      expect(s.creditBalance, cop(50000));
      expect(s.suggestedPayment(today), cop(0));
    });
  });

  group('CardRules: validación y cuota de manejo', () {
    CardInput input({
      int statementDay = 30,
      int dueDay = 15,
      Money? debt,
      Money? limit,
      HandlingFee? fee,
    }) => CardInput(
      name: 'Visa',
      currencyCode: 'COP',
      creditLimit: limit ?? cop(2000000),
      currentDebt: debt ?? cop(0),
      openingDate: today,
      statementDay: statementDay,
      dueDay: dueDay,
      fee: fee,
    );

    test('acepta una tarjeta válida', () {
      CardRules.validate(
        input(
          debt: cop(300000),
          fee: HandlingFee(
            amount: cop(30000),
            frequency: FeeFrequency.monthly,
            nextChargeDate: d(2026, 11, 30),
          ),
        ),
      );
    });

    test('rechaza datos inválidos', () {
      expect(() => CardRules.validate(input(statementDay: 0)), throwsDomain());
      expect(() => CardRules.validate(input(dueDay: 32)), throwsDomain());
      expect(
        () => CardRules.validate(input(statementDay: 15, dueDay: 15)),
        throwsDomain('mismo'),
      );
      expect(() => CardRules.validate(input(debt: cop(-1))), throwsDomain());
      expect(() => CardRules.validate(input(limit: cop(-1))), throwsDomain());
      expect(
        () => CardRules.validate(input(limit: const Money(100, 'USD'))),
        throwsDomain('moneda'),
      );
      HandlingFee feeOf(Money m, LocalDate next) => HandlingFee(
        amount: m,
        frequency: FeeFrequency.monthly,
        nextChargeDate: next,
      );
      expect(
        () => CardRules.validate(input(fee: feeOf(cop(0), today))),
        throwsDomain(),
      );
      expect(
        () => CardRules.validate(
          input(fee: feeOf(const Money(100, 'USD'), today)),
        ),
        throwsDomain('moneda'),
      );
      expect(
        () => CardRules.validate(
          input(fee: feeOf(cop(30000), today.addDays(-1))),
        ),
        throwsDomain('anterior'),
      );
    });

    test('cobros pendientes hasta hoy y el siguiente, sin duplicar', () {
      final r = CardRules.dueFees(
        HandlingFee(
          amount: cop(30000),
          frequency: FeeFrequency.monthly,
          nextChargeDate: d(2026, 9, 30),
        ),
        30,
        today,
      );
      expect(r.due, [d(2026, 9, 30), d(2026, 10, 30)]);
      expect(r.next, d(2026, 11, 30));
    });

    test('trimestral, ajustado a febrero, sin arrastrar el ajuste', () {
      final r = CardRules.dueFees(
        HandlingFee(
          amount: cop(30000),
          frequency: FeeFrequency.quarterly,
          nextChargeDate: d(2026, 11, 30),
        ),
        30,
        d(2027, 3, 1),
      );
      expect(r.due, [d(2026, 11, 30), d(2027, 2, 28)]);
      expect(r.next, d(2027, 5, 30));
    });

    test('nada pendiente si el próximo cobro es en el futuro', () {
      final r = CardRules.dueFees(
        HandlingFee(
          amount: cop(30000),
          frequency: FeeFrequency.annual,
          nextChargeDate: d(2026, 11, 30),
        ),
        30,
        today,
      );
      expect(r.due, isEmpty);
      expect(r.next, d(2026, 11, 30));
    });
  });

  group('Planes anteriores a la app (D24)', () {
    final cycle = CardCycle(statementDay: 30, dueDay: 15);
    LegacyPlanInput input({
      int total = 12,
      int paid = 4,
      int pending = 800000,
      String description = 'Nevera',
    }) => LegacyPlanInput(
      cardId: 'visa',
      description: description,
      totalCount: total,
      paidCount: paid,
      pending: cop(pending),
      nextDue: d(2026, 12, 15),
    );

    test(r'cuota 4 de 12, faltan $800.000: 8 cuotas de $100.000', () {
      final s = CardRules.legacySchedule(
        input(),
        openingDebt: cop(1500000),
        otherLegacyPending: cop(0),
        cycle: cycle,
      );
      expect(s, hasLength(8));
      expect(s.first.number, 5);
      expect(s.last.number, 12);
      expect(s.first.dueDate, d(2026, 12, 15));
      expect(s.last.dueDate, d(2027, 7, 15));
      expect(s.every((i) => i.principal == cop(100000)), isTrue);
    });

    test('no puede superar la deuda inicial de la tarjeta', () {
      expect(
        () => CardRules.legacySchedule(
          input(),
          openingDebt: cop(1000000),
          otherLegacyPending: cop(300000),
          cycle: cycle,
        ),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'message',
            contains(r'$700.000'),
          ),
        ),
      );
      // Una tarjeta que empezó sin deuda no admite planes anteriores.
      expect(
        () => CardRules.legacySchedule(
          input(),
          openingDebt: cop(0),
          otherLegacyPending: cop(0),
          cycle: cycle,
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('validaciones de cuotas y descripción', () {
      for (final bad in [
        input(paid: 12),
        input(paid: -1),
        input(total: 1, paid: 0),
        input(description: '  '),
        input(pending: 0),
      ]) {
        expect(
          () => CardRules.legacySchedule(
            bad,
            openingDebt: cop(5000000),
            otherLegacyPending: cop(0),
            cycle: cycle,
          ),
          throwsA(isA<DomainException>()),
        );
      }
    });

    test('la vista del plan cuenta las cuotas pagadas antes', () {
      final plan = InstallmentPlanView(
        cardId: 'visa',
        cardName: 'Visa',
        id: 'p',
        purchaseDate: d(2026, 8, 1),
        total: cop(200000),
        priorPaidCount: 4,
        description: 'Nevera',
        installments: [
          for (var n = 5; n <= 6; n++)
            InstallmentView(
              id: '$n',
              number: n,
              dueDate: d(2026, 12, 15),
              principal: cop(100000),
              isPaid: n == 5,
            ),
        ],
      );
      expect(plan.isLegacy, isTrue);
      expect(plan.count, 6);
      expect(plan.paidCount, 5);
      expect(plan.pendingPrincipal, cop(100000));
      expect(plan.isCompleted, isFalse);
    });
  });
}

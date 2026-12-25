import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int m, int day, [int y = 2026]) => LocalDate(y, m, day);
final today = d(12, 24);

var _n = 0;
TransactionView tx(
  TransactionType type,
  LocalDate date,
  int amount, {
  String? category,
  bool savings = false,
  String? rule,
}) => TransactionView(
  id: 't${_n++}',
  type: type,
  date: date,
  lines: [
    TransactionLine(
      accountId: 'banco',
      accountName: 'Banco',
      amount: cop(amount),
    ),
    if (type == TransactionType.transfer)
      TransactionLine(
        accountId: 'ahorro',
        accountName: 'Ahorro',
        amount: cop(-amount),
      ),
  ],
  categoryId: category,
  categoryName: category,
  isSavings: savings,
  recurringRuleId: rule,
);

TransactionView expense(LocalDate date, int amount, {String cat = 'mercado'}) =>
    tx(TransactionType.expense, date, -amount, category: cat);
TransactionView income(LocalDate date, int amount) =>
    tx(TransactionType.income, date, amount, category: 'salario');

Account account(String id, AccountKind kind) => Account(
  id: id,
  name: id,
  kind: kind,
  currencyCode: 'COP',
  openingBalance: cop(0),
  openingDate: d(1, 1),
);

AchievementFacts facts({
  List<TransactionView> transactions = const [],
  DateTime? lastBackup,
  List<Budget> budgets = const [],
  int pendingDetected = 0,
  int pendingRecurring = 0,
  bool handledDetected = false,
  List<Debt> debts = const [],
  List<Loan> loans = const [],
  List<InstallmentPlanView> plans = const [],
  bool hasRecurringRule = false,
  bool pinEnabled = false,
  bool sheetsExported = false,
  AchievementTraces traces = AchievementTraces.none,
  bool widgetPinned = false,
}) => AchievementFacts(
  today: today,
  mainCurrency: 'COP',
  transactions: transactions,
  lastBackup: lastBackup,
  budgets: budgets,
  pendingDetected: pendingDetected,
  pendingRecurring: pendingRecurring,
  handledDetected: handledDetected,
  debts: debts,
  loans: loans,
  installmentPlans: plans,
  hasRecurringRule: hasRecurringRule,
  pinEnabled: pinEnabled,
  sheetsExported: sheetsExported,
  traces: traces,
  widgetPinned: widgetPinned,
);

int count(Achievement a, AchievementFacts f) => AchievementRules.counts(f)[a]!;

void main() {
  test('hay 20 logros: 8 de hábitos y 12 por descubrir; solo 4 se repiten', () {
    expect(Achievement.values, hasLength(20));
    expect(Achievement.of(AchievementGroup.habits), hasLength(8));
    expect(Achievement.of(AchievementGroup.discover), [
      Achievement.scanned,
      Achievement.captured,
      Achievement.autopilot,
      Achievement.withPlan,
      Achievement.reconciled,
      Achievement.withFriends,
      Achievement.withReceipt,
      Achievement.locked,
      Achievement.oneTap,
      Achievement.inCalendar,
      Achievement.sheetReady,
      Achievement.shared,
    ]);
    // Los que solo se ganan al hacerlo son de Descubre Hoymoni.
    expect(
      Achievement.byAction.every((a) => a.group == AchievementGroup.discover),
      isTrue,
    );
    expect(Achievement.values.where((a) => a.repeats), [
      Achievement.fullMonth,
      Achievement.withinBudget,
      Achievement.greenMonth,
      Achievement.debtCleared,
    ]);
  });

  test('sin datos no hay ningún logro', () {
    expect(AchievementRules.counts(facts()).values, everyElement(0));
  });

  group('Primer paso', () {
    test('se gana con el primer movimiento', () {
      expect(
        count(
          Achievement.firstStep,
          facts(transactions: [expense(d(12, 3), 10000)]),
        ),
        1,
      );
    });

    test('un ajuste de saldo no cuenta', () {
      expect(
        count(
          Achievement.firstStep,
          facts(transactions: [tx(TransactionType.adjustment, d(12, 3), 5000)]),
        ),
        0,
      );
    });
  });

  test('Datos a salvo: con la primera copia', () {
    expect(count(Achievement.dataSafe, facts()), 0);
    expect(
      count(Achievement.dataSafe, facts(lastBackup: DateTime(2026, 12, 20))),
      1,
    );
  });

  group('Mes completo', () {
    test('las semanas son 1–7, 8–14, 15–21 y del 22 al final', () {
      expect(AchievementRules.weekOf(d(12, 1)), 0);
      expect(AchievementRules.weekOf(d(12, 7)), 0);
      expect(AchievementRules.weekOf(d(12, 8)), 1);
      expect(AchievementRules.weekOf(d(12, 21)), 2);
      expect(AchievementRules.weekOf(d(12, 22)), 3);
      expect(AchievementRules.weekOf(d(12, 31)), 3);
    });

    test('cuenta cada mes con algo en las cuatro semanas', () {
      final f = facts(
        transactions: [
          for (final day in [2, 9, 16, 28]) expense(d(10, day), 1000),
          for (final day in [1, 8, 15]) expense(d(11, day), 1000),
          for (final day in [5, 12, 19, 23]) expense(d(12, day), 1000),
        ],
      );
      expect(count(Achievement.fullMonth, f), 2);
    });
  });

  group('Todo al día', () {
    test('sin nada pendiente después de revisar algo', () {
      expect(count(Achievement.allClear, facts(handledDetected: true)), 1);
      expect(
        count(
          Achievement.allClear,
          facts(transactions: [expense(d(12, 1), 500)]),
        ),
        0,
        reason: 'sin nada revisado, no hay nada que celebrar',
      );
      expect(
        count(
          Achievement.allClear,
          facts(
            transactions: [
              tx(TransactionType.expense, d(12, 1), -500, rule: 'arriendo'),
            ],
          ),
        ),
        1,
      );
    });

    test('con algo pendiente, no', () {
      expect(
        count(
          Achievement.allClear,
          facts(handledDetected: true, pendingDetected: 1),
        ),
        0,
      );
      expect(
        count(
          Achievement.allClear,
          facts(handledDetected: true, pendingRecurring: 2),
        ),
        0,
      );
    });
  });

  group('Dentro del presupuesto', () {
    final budget = Budget(
      id: 'b',
      categoryId: 'mercado',
      limit: cop(100000),
      alertPercent: 80,
      since: d(10, 15),
    );

    test('cuenta los meses terminados sin pasarse', () {
      final f = facts(
        budgets: [budget],
        transactions: [
          expense(d(10, 20), 90000),
          expense(d(11, 3), 150000),
          // Diciembre aún no termina.
          expense(d(12, 3), 10000),
        ],
      );
      expect(count(Achievement.withinBudget, f), 1);
    });

    test('un mes antes de crear el presupuesto no cuenta', () {
      final f = facts(
        budgets: [budget],
        transactions: [expense(d(9, 3), 1000), expense(d(11, 3), 1000)],
      );
      expect(
        count(Achievement.withinBudget, f),
        2,
        reason: 'octubre y noviembre',
      );
      final late = facts(
        budgets: [
          Budget(
            id: 'b',
            categoryId: 'mercado',
            limit: cop(100000),
            alertPercent: 80,
            since: d(12, 1),
          ),
        ],
        transactions: [expense(d(10, 3), 1000)],
      );
      expect(count(Achievement.withinBudget, late), 0);
    });

    test('sin presupuestos no se gana', () {
      expect(
        count(
          Achievement.withinBudget,
          facts(transactions: [expense(d(10, 3), 1000)]),
        ),
        0,
      );
    });
  });

  group('Mes en verde', () {
    test('cuenta los meses terminados con más ingresos que gastos', () {
      final f = facts(
        transactions: [
          income(d(10, 1), 3000000),
          expense(d(10, 9), 1000000),
          income(d(11, 1), 1000000),
          expense(d(11, 9), 1500000),
          // Diciembre aún no termina.
          income(d(12, 1), 3000000),
        ],
      );
      expect(count(Achievement.greenMonth, f), 1);
    });

    test('un mes sin ingresos no está en verde', () {
      expect(
        count(
          Achievement.greenMonth,
          facts(transactions: [expense(d(10, 3), 0)]),
        ),
        0,
      );
    });
  });

  test('Primer ahorro: con el primer aporte confirmado', () {
    expect(
      count(
        Achievement.firstSaving,
        facts(transactions: [tx(TransactionType.transfer, d(12, 1), -50000)]),
      ),
      0,
      reason: 'una transferencia cualquiera no es un aporte',
    );
    expect(
      count(
        Achievement.firstSaving,
        facts(
          transactions: [
            tx(TransactionType.transfer, d(12, 1), -50000, savings: true),
          ],
        ),
      ),
      1,
    );
  });

  group('Deuda saldada', () {
    const juan = Person(id: 'p', name: 'Juan');
    Debt debt(int balance, int paid) => Debt(
      account: account('juan', AccountKind.personReceivable),
      person: juan,
      balance: cop(balance),
      paid: cop(paid),
    );
    Loan loan({required int pending, required int paidInApp}) => Loan(
      account: account('libre', AccountKind.bankLoan),
      terms: LoanTerms(
        principal: cop(1000000),
        rate: null,
        termCount: 10,
        installment: cop(100000),
        insurance: cop(0),
        firstDue: d(1, 10),
      ),
      pending: cop(pending),
      paidInApp: paidInApp,
      costPaid: cop(0),
    );
    InstallmentPlanView plan({required bool lastPaid, int prior = 0}) =>
        InstallmentPlanView(
          cardId: 'visa',
          cardName: 'Visa',
          id: 'p$prior$lastPaid',
          purchaseDate: d(8, 1),
          total: cop(200000),
          priorPaidCount: prior,
          installments: [
            for (var n = prior + 1; n <= 2; n++)
              InstallmentView(
                id: '$n',
                number: n,
                dueDate: d(9 + n, 15),
                principal: cop(100000),
                isPaid: n < 2 || lastPaid,
              ),
          ],
        );

    test('cuenta deudas, préstamos y compras a cuotas pagadas del todo', () {
      final f = facts(
        debts: [debt(0, 50000), debt(20000, 30000)],
        loans: [
          loan(pending: 0, paidInApp: 10),
          loan(pending: 500000, paidInApp: 5),
        ],
        plans: [plan(lastPaid: true), plan(lastPaid: false)],
      );
      expect(count(Achievement.debtCleared, f), 3);
    });

    test('lo que ya estaba pagado al registrarlo no cuenta', () {
      final f = facts(
        debts: [debt(0, 0)],
        loans: [loan(pending: 0, paidInApp: 0)],
        plans: [plan(lastPaid: true, prior: 2)],
      );
      expect(count(Achievement.debtCleared, f), 0);
    });
  });

  group('Descubre Hoymoni (D111)', () {
    test('Sin teclear: con una factura con QR', () {
      expect(count(Achievement.scanned, facts()), 0);
      expect(
        count(
          Achievement.scanned,
          facts(traces: const AchievementTraces(invoice: true)),
        ),
        1,
      );
    });

    test('Te avisé: al confirmar un movimiento detectado', () {
      expect(count(Achievement.captured, facts(handledDetected: true)), 1);
    });

    test('Piloto automático: con un pago que se repite', () {
      expect(count(Achievement.autopilot, facts(hasRecurringRule: true)), 1);
    });

    test('Con un plan: con un presupuesto', () {
      expect(count(Achievement.withPlan, facts()), 0);
      expect(
        count(
          Achievement.withPlan,
          facts(
            budgets: [
              Budget(
                id: 'b',
                categoryId: 'mercado',
                limit: cop(100000),
                alertPercent: 80,
              ),
            ],
          ),
        ),
        1,
      );
    });

    test('Cuentas claras: con una conciliación', () {
      expect(
        count(
          Achievement.reconciled,
          facts(traces: const AchievementTraces(reconciliation: true)),
        ),
        1,
      );
    });

    test('Entre amigos: con una deuda o un gasto compartido', () {
      expect(
        count(
          Achievement.withFriends,
          facts(
            debts: [
              Debt(
                account: account('ana', AccountKind.personReceivable),
                person: const Person(id: 'a', name: 'Ana'),
                balance: cop(10000),
                paid: cop(0),
              ),
            ],
          ),
        ),
        1,
      );
      expect(
        count(
          Achievement.withFriends,
          facts(traces: const AchievementTraces(sharedExpense: true)),
        ),
        1,
      );
    });

    test('Con soporte: con un comprobante', () {
      expect(
        count(
          Achievement.withReceipt,
          facts(traces: const AchievementTraces(attachment: true)),
        ),
        1,
      );
    });

    test('Bajo llave: con el PIN activo', () {
      expect(count(Achievement.locked, facts(pinEnabled: true)), 1);
    });

    test('A un toque: con un widget puesto', () {
      expect(count(Achievement.oneTap, facts(widgetPinned: true)), 1);
    });

    test('Hoja lista: con una exportación a Google Sheets', () {
      expect(count(Achievement.sheetReady, facts(sheetsExported: true)), 1);
    });

    test('los que solo se saben al hacerlo no salen de los datos', () {
      final all = facts(
        handledDetected: true,
        hasRecurringRule: true,
        pinEnabled: true,
        sheetsExported: true,
        widgetPinned: true,
        traces: const AchievementTraces(
          invoice: true,
          attachment: true,
          reconciliation: true,
          sharedExpense: true,
        ),
      );
      for (final a in Achievement.byAction) {
        expect(count(a, all), 0, reason: a.name);
      }
    });
  });

  group('Lo guardado', () {
    final now = DateTime(2026, 12, 24, 10);
    final later = DateTime(2026, 12, 30, 10);
    Map<Achievement, int> only(Map<Achievement, int> some) => {
      for (final a in Achievement.values) a: some[a] ?? 0,
    };

    test('la primera vez, lo que ya tenía se reconoce sin celebrar', () {
      final first = AchievementRules.update(
        const [],
        only({Achievement.firstStep: 1, Achievement.greenMonth: 3}),
        now,
      );
      expect(first, hasLength(Achievement.values.length));
      expect(AchievementRules.toCelebrate(first), isEmpty);
      final step = first.firstWhere(
        (r) => r.achievement == Achievement.firstStep,
      );
      expect(step.count, 1);
      expect(step.earnedAt, isNull, reason: 'ya lo tenía');
      expect(
        first.firstWhere((r) => r.achievement == Achievement.greenMonth).count,
        3,
      );
    });

    test('lo que se gana después espera su celebración, con su fecha', () {
      final first = AchievementRules.update(const [], only({}), now);
      final next = AchievementRules.update(
        first,
        only({Achievement.dataSafe: 1}),
        later,
      );
      expect(AchievementRules.toCelebrate(next), [Achievement.dataSafe]);
      expect(
        next.firstWhere((r) => r.achievement == Achievement.dataSafe).earnedAt,
        later,
      );
    });

    test('un logro nunca baja, y el que no se repite queda en 1', () {
      final first = AchievementRules.update(
        const [],
        only({Achievement.greenMonth: 2, Achievement.firstStep: 1}),
        now,
      );
      final next = AchievementRules.update(
        first,
        only({Achievement.greenMonth: 1, Achievement.firstStep: 0}),
        later,
      );
      expect(
        next.firstWhere((r) => r.achievement == Achievement.greenMonth).count,
        2,
      );
      expect(
        next.firstWhere((r) => r.achievement == Achievement.firstStep).count,
        1,
      );
      expect(AchievementRules.toCelebrate(next), isEmpty);
    });

    test('al repetirse, se celebra otra vez y conserva la primera fecha', () {
      final first = AchievementRules.update(const [], only({}), now);
      final once = AchievementRules.update(
        first,
        only({Achievement.greenMonth: 1}),
        now,
      );
      final celebrated = [
        for (final r in once)
          AchievementRecord(
            achievement: r.achievement,
            count: r.count,
            celebrated: r.count,
            earnedAt: r.earnedAt,
          ),
      ];
      final twice = AchievementRules.update(
        celebrated,
        only({Achievement.greenMonth: 2}),
        later,
      );
      final green = twice.firstWhere(
        (r) => r.achievement == Achievement.greenMonth,
      );
      expect(green.count, 2);
      expect(green.earnedAt, now);
      expect(AchievementRules.toCelebrate(twice), [Achievement.greenMonth]);
    });

    test('uno que llega con una versión nueva (D111) se reconoce sin '
        'celebrar; si aún no lo tenía, se celebra al ganarlo', () {
      // Lo guardado antes de D111: solo los 8 de hábitos, ya celebrados.
      final before = [
        for (final a in Achievement.of(AchievementGroup.habits))
          AchievementRecord(achievement: a, count: 0, celebrated: 0),
      ];
      final upgraded = AchievementRules.update(
        before,
        only({Achievement.autopilot: 1}),
        now,
      );
      expect(upgraded, hasLength(Achievement.values.length));
      expect(AchievementRules.toCelebrate(upgraded), isEmpty);
      final autopilot = upgraded.firstWhere(
        (r) => r.achievement == Achievement.autopilot,
      );
      expect(autopilot.count, 1);
      expect(autopilot.earnedAt, isNull, reason: 'ya lo tenía');
      final later_ = AchievementRules.update(
        upgraded,
        only({Achievement.autopilot: 1, Achievement.withPlan: 1}),
        later,
      );
      expect(AchievementRules.toCelebrate(later_), [Achievement.withPlan]);
    });

    test('los que se ganan al hacerlo no se pierden al recalcular', () {
      final first = AchievementRules.update(const [], only({}), now);
      final unlocked = [
        for (final r in first)
          r.achievement == Achievement.shared
              ? AchievementRecord(
                  achievement: r.achievement,
                  count: 1,
                  celebrated: 0,
                  earnedAt: later,
                )
              : r,
      ];
      final again = AchievementRules.update(
        unlocked,
        AchievementRules.counts(facts()),
        later,
      );
      final shared = again.firstWhere(
        (r) => r.achievement == Achievement.shared,
      );
      expect(shared.count, 1);
      expect(AchievementRules.toCelebrate(again), [Achievement.shared]);
    });

    test('se guardan por nombre', () {
      for (final a in Achievement.values) {
        expect(Achievement.byName(a.name), a);
      }
      expect(Achievement.byName('otro'), isNull);
    });
  });
}

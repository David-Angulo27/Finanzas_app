import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/domain/reminders/notification_preferences.dart';
import 'package:finanzas_app/domain/reminders/reminder_planner.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);
final today = d(2026, 11, 26);
final november = YearMonth(2026, 11);

const food = Category(
  id: 'food',
  name: 'Alimentación',
  kind: CategoryKind.expense,
  emoji: '🍽️',
);
const salary = Category(
  id: 'salary',
  name: 'Trabajo',
  kind: CategoryKind.income,
  emoji: '💼',
);

int _seq = 0;

/// Movimiento ya registrado, con sus partidas.
TransactionView tx(
  TransactionType type,
  LocalDate date,
  List<(String, Money)> lines, {
  String? category,
}) => TransactionView(
  id: 't${_seq++}',
  type: type,
  date: date,
  categoryId: category,
  lines: [
    for (final (account, amount) in lines)
      TransactionLine(accountId: account, accountName: account, amount: amount),
  ],
);

Budget budget(int limit, {int alert = 80, String currency = 'COP'}) => Budget(
  id: 'b1',
  categoryId: food.id,
  limit: Money.major(limit, currency),
  alertPercent: alert,
);

BudgetStatus status(int limit, int spent, {int alert = 80}) => BudgetStatus(
  budget: budget(limit, alert: alert),
  category: food,
  month: november,
  spent: cop(spent),
);

RecurringRule rule({
  LocalDate? start,
  LocalDate? next,
  LocalDate? end,
  RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
  bool automatic = false,
  bool paused = false,
  String description = 'Arriendo',
}) => RecurringRule(
  id: 'r-$description',
  type: TransactionType.expense,
  amount: cop(1500000),
  accountId: 'bank',
  categoryId: 'home',
  description: description,
  frequency: frequency,
  startDate: start ?? next ?? today,
  nextDate: next ?? start ?? today,
  endDate: end,
  isAutomatic: automatic,
  isPaused: paused,
);

Matcher throwsDomain([String? text]) => throwsA(
  isA<DomainException>().having(
    (e) => e.message,
    'message',
    text == null ? anything : contains(text),
  ),
);

void main() {
  group('YearMonth', () {
    test('límites del mes, bisiestos y cambio de año', () {
      expect(november.first, d(2026, 11, 1));
      expect(november.last, d(2026, 11, 30));
      expect(YearMonth(2028, 2).length, 29);
      expect(YearMonth(2026, 12).next, YearMonth(2027, 1));
      expect(YearMonth(2026, 1).previous, YearMonth(2025, 12));
      expect(november.daysLeftFrom(today), 5);
      expect(november.daysLeftFrom(d(2026, 12, 1)), 0);
      expect(november.toIso(), '2026-11');
    });
  });

  group('Presupuestos: lo gastado se deriva de los movimientos', () {
    test('cuenta gastos y cargos de tarjeta del mes y la categoría', () {
      final txs = [
        tx(TransactionType.expense, d(2026, 11, 3), [
          ('cash', cop(-50000)),
        ], category: food.id),
        // Con tarjeta: también es gasto.
        tx(TransactionType.expense, d(2026, 11, 10), [
          ('card', cop(-120000)),
        ], category: food.id),
        tx(TransactionType.cardFee, d(2026, 11, 30), [
          ('card', cop(-10000)),
        ], category: food.id),
        // Otro mes, otra categoría, otra moneda: no cuentan.
        tx(TransactionType.expense, d(2026, 10, 31), [
          ('cash', cop(-999)),
        ], category: food.id),
        tx(TransactionType.expense, d(2026, 11, 5), [
          ('cash', cop(-777)),
        ], category: 'transport'),
        tx(TransactionType.expense, d(2026, 11, 5), [
          ('usd', const Money(-500, 'USD')),
        ], category: food.id),
        // Transferencias y pagos de tarjeta no son gasto.
        tx(TransactionType.transfer, d(2026, 11, 6), [
          ('bank', cop(-300000)),
          ('cash', cop(300000)),
        ]),
        tx(TransactionType.cardPayment, d(2026, 11, 15), [
          ('bank', cop(-120000)),
          ('card', cop(120000)),
        ]),
      ];
      expect(
        BudgetRules.spent(
          txs,
          categoryId: food.id,
          currencyCode: 'COP',
          month: november,
        ),
        cop(180000),
      );
    });

    test('una compra a 12 cuotas cuenta completa en el mes de la compra', () {
      final txs = [
        tx(TransactionType.expense, d(2026, 11, 20), [
          ('card', cop(-1200000)),
        ], category: food.id),
      ];
      Money spentIn(YearMonth m) => BudgetRules.spent(
        txs,
        categoryId: food.id,
        currencyCode: 'COP',
        month: m,
      );
      expect(spentIn(november), cop(1200000));
      expect(spentIn(november.next), cop(0));
    });

    test('niveles: aviso desde el umbral, excedido solo al pasarse', () {
      expect(status(500000, 399999).level, BudgetLevel.ok);
      expect(status(500000, 400000).level, BudgetLevel.warning);
      expect(status(500000, 500000).level, BudgetLevel.warning);
      expect(status(500000, 500001).level, BudgetLevel.exceeded);
      expect(status(500000, 100000, alert: 20).level, BudgetLevel.warning);
    });

    test('restante, porcentaje y gasto diario sugerido', () {
      final s = status(600000, 300000);
      expect(s.remaining, cop(300000));
      expect(s.percentUsed, 50);
      expect(s.dailyAllowance(today), cop(60000)); // 5 días: 26–30
      // Se redondea a pesos enteros hacia abajo: nunca sugiere de más.
      expect(status(100000, 0).dailyAllowance(d(2026, 11, 28)), cop(33333));
      expect(status(500000, 600000).remaining, cop(-100000));
      expect(status(500000, 600000).dailyAllowance(today), cop(0));
      expect(status(500000, 0).dailyAllowance(d(2026, 12, 1)), cop(0));
    });

    test('ordena por uso y omite categorías inexistentes', () {
      final list = BudgetRules.statuses(
        budgets: [
          budget(100000),
          const Budget(
            id: 'b2',
            categoryId: 'deleted',
            limit: Money(100, 'COP'),
            alertPercent: 80,
          ),
        ],
        categories: {food.id: food},
        transactions: [
          tx(TransactionType.expense, today, [
            ('cash', cop(-90000)),
          ], category: food.id),
        ],
        month: november,
      );
      expect(list.single.percentUsed, 90);
    });

    test('validación', () {
      BudgetInput input({int limit = 1000, int alert = 80}) => BudgetInput(
        categoryId: food.id,
        limit: cop(limit),
        alertPercent: alert,
      );
      BudgetRules.validate(input(), food);
      expect(() => BudgetRules.validate(input(), null), throwsDomain());
      expect(
        () => BudgetRules.validate(input(), salary),
        throwsDomain('gasto'),
      );
      expect(() => BudgetRules.validate(input(limit: 0), food), throwsDomain());
      expect(() => BudgetRules.validate(input(alert: 0), food), throwsDomain());
      expect(
        () => BudgetRules.validate(input(alert: 101), food),
        throwsDomain(),
      );
    });
  });

  group('Recurrentes: calendario', () {
    test('mensual conserva el día de inicio sin arrastrar el ajuste', () {
      final start = d(2027, 1, 31);
      final feb = RecurrenceRules.next(
        start,
        RecurrenceFrequency.monthly,
        start,
      );
      expect(feb, d(2027, 2, 28));
      expect(
        RecurrenceRules.next(feb, RecurrenceFrequency.monthly, start),
        d(2027, 3, 31),
      );
    });

    test('semanal, quincenal, trimestral y anual (29 de febrero)', () {
      expect(
        RecurrenceRules.next(today, RecurrenceFrequency.weekly, today),
        d(2026, 12, 3),
      );
      expect(
        RecurrenceRules.next(today, RecurrenceFrequency.biweekly, today),
        d(2026, 12, 10),
      );
      expect(
        RecurrenceRules.next(today, RecurrenceFrequency.quarterly, today),
        d(2027, 2, 26),
      );
      final leap = d(2028, 2, 29);
      final y2029 = RecurrenceRules.next(
        leap,
        RecurrenceFrequency.yearly,
        leap,
      );
      expect(y2029, d(2029, 2, 28));
      final y2030 = RecurrenceRules.next(
        y2029,
        RecurrenceFrequency.yearly,
        leap,
      );
      final y2031 = RecurrenceRules.next(
        y2030,
        RecurrenceFrequency.yearly,
        leap,
      );
      expect(
        RecurrenceRules.next(y2031, RecurrenceFrequency.yearly, leap),
        d(2032, 2, 29),
      );
    });

    test('ocurrencias vencidas hasta hoy, respetando la fecha final', () {
      final r = rule(start: d(2026, 9, 5));
      expect(RecurrenceRules.occurrencesUntil(r, today), [
        d(2026, 9, 5),
        d(2026, 10, 5),
        d(2026, 11, 5),
      ]);
      final ended = rule(start: d(2026, 9, 5), end: d(2026, 10, 10));
      expect(RecurrenceRules.occurrencesUntil(ended, today), [
        d(2026, 9, 5),
        d(2026, 10, 5),
      ]);
      final finished = rule(
        start: d(2026, 9, 5),
        next: d(2026, 11, 5),
        end: d(2026, 10, 10),
      );
      expect(finished.isFinished, isTrue);
      expect(RecurrenceRules.occurrencesUntil(finished, today), isEmpty);
    });

    test('pendientes: solo reglas activas y no automáticas, en orden', () {
      final pending = RecurrenceRules.pending([
        rule(start: d(2026, 11, 20), description: 'Gimnasio'),
        rule(start: d(2026, 10, 25), description: 'Arriendo'),
        rule(start: d(2026, 11, 1), automatic: true, description: 'Netflix'),
        rule(start: d(2026, 11, 1), paused: true, description: 'Pausada'),
        rule(start: d(2026, 12, 1), description: 'Futura'),
      ], today);
      expect(pending.map((p) => '${p.rule.title} ${p.date}'), [
        'Arriendo 2026-10-25',
        'Gimnasio 2026-11-20',
        'Arriendo 2026-11-25',
      ]);
    });

    test('al reactivar no se crean pendientes del pasado', () {
      expect(
        RecurrenceRules.firstOnOrAfter(
          d(2026, 1, 31),
          RecurrenceFrequency.monthly,
          today,
        ),
        d(2026, 11, 30),
      );
      expect(
        RecurrenceRules.firstOnOrAfter(
          d(2027, 1, 1),
          RecurrenceFrequency.monthly,
          today,
        ),
        d(2027, 1, 1),
      );
    });

    group('próxima fecha al guardar (D85)', () {
      LocalDate save({
        RecurringRule? current,
        required LocalDate start,
        RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
        bool automatic = false,
        LocalDate? last,
      }) => RecurrenceRules.nextAfterSave(
        current: current,
        startDate: start,
        frequency: frequency,
        isAutomatic: automatic,
        today: today,
        lastRecorded: last,
      );

      test('nueva: a mano desde su inicio; automática, desde hoy', () {
        expect(save(start: d(2026, 11, 1)), d(2026, 11, 1));
        expect(save(start: d(2026, 11, 1), automatic: true), d(2026, 12, 1));
        expect(save(start: today, automatic: true), today);
        expect(save(start: d(2027, 3, 8), automatic: true), d(2027, 3, 8));
      });

      test('adelantar el inicio trae la próxima fecha al mes que toca', () {
        final far = rule(start: d(2027, 5, 1));
        expect(save(current: far, start: d(2026, 11, 1)), d(2026, 12, 1));
        expect(save(current: far, start: d(2026, 12, 15)), d(2026, 12, 15));
        expect(save(current: far, start: d(2027, 8, 1)), d(2027, 8, 1));
      });

      test('de anual a mensual no espera un año', () {
        final yearly = rule(
          start: d(2026, 11, 5),
          next: d(2027, 11, 5),
          frequency: RecurrenceFrequency.yearly,
        );
        expect(
          save(current: yearly, start: d(2026, 11, 5), last: d(2026, 11, 5)),
          d(2026, 12, 5),
        );
      });

      test('lo ya registrado no se repite al cambiar el calendario', () {
        // La de hoy ya se registró: semanal, la siguiente es en 7 días.
        final paid = rule(start: today, next: d(2026, 12, 26));
        expect(
          save(
            current: paid,
            start: today,
            frequency: RecurrenceFrequency.weekly,
            last: today,
          ),
          d(2026, 12, 3),
        );
      });

      test('volverla automática deja atrás lo vencido, y solo eso', () {
        final overdue = rule(start: d(2026, 11, 1));
        expect(
          save(current: overdue, start: d(2026, 11, 1), automatic: true),
          d(2026, 12, 1),
        );
        final dueToday = rule(start: today);
        expect(save(current: dueToday, start: today, automatic: true), today);
        // Sin saldo ese día: sigue pendiente aunque se edite (D70).
        final unpaid = rule(start: d(2026, 11, 20), automatic: true);
        expect(
          save(current: unpaid, start: d(2026, 11, 20), automatic: true),
          d(2026, 11, 20),
        );
      });
    });

    group('fecha lejana por error (D85)', () {
      test('vuelve a la que toca', () {
        // Mensual desde el 1 nov, con la próxima en mayo.
        final far = rule(start: d(2026, 11, 1), next: d(2027, 5, 1));
        expect(RecurrenceRules.repairedNext(far, today), d(2026, 12, 1));
        // También si solo se saltó un mes.
        final one = rule(start: d(2026, 11, 1), next: d(2027, 1, 1));
        expect(RecurrenceRules.repairedNext(one, today), d(2026, 12, 1));
        // La de diciembre ya se había registrado unos días antes.
        expect(
          RecurrenceRules.repairedNext(
            far,
            today,
            lastRecorded: d(2026, 11, 25),
          ),
          d(2027, 1, 1),
        );
      });

      test('no toca las que están bien', () {
        LocalDate repaired(RecurringRule r, {LocalDate? last}) =>
            RecurrenceRules.repairedNext(r, today, lastRecorded: last);
        // Vencida, futura y la siguiente.
        for (final r in [
          rule(start: d(2026, 10, 5)),
          rule(start: d(2027, 5, 1)),
          rule(start: d(2026, 11, 5), next: d(2026, 12, 5)),
          // La de hoy se omitió.
          rule(start: today, next: d(2026, 12, 26)),
        ]) {
          expect(repaired(r), r.nextDate);
        }
        // Se registró antes de tiempo, con el mensaje del banco.
        final early = rule(start: d(2026, 11, 1), next: d(2027, 1, 1));
        expect(repaired(early, last: d(2026, 11, 25)), d(2027, 1, 1));
        // El reloj del teléfono está atrasado.
        final clock = rule(start: d(2026, 1, 5), next: d(2027, 3, 5));
        expect(repaired(clock, last: d(2027, 2, 5)), d(2027, 3, 5));
      });
    });

    test('plantilla: borrador con el importe real y validaciones', () {
      final draft = rule().draftFor(today, amount: cop(1450000));
      expect(draft, isA<ExpenseDraft>());
      expect(draft.amount, cop(1450000));
      expect((draft as ExpenseDraft).categoryId, 'home');

      RecurringInput input({
        TransactionType type = TransactionType.expense,
        int amount = 1000,
        LocalDate? end,
        String? category = 'home',
      }) => RecurringInput(
        type: type,
        amount: cop(amount),
        accountId: 'bank',
        categoryId: category,
        frequency: RecurrenceFrequency.monthly,
        startDate: today,
        endDate: end,
      );
      RecurrenceRules.validate(input());
      expect(
        () => RecurrenceRules.validate(input(type: TransactionType.cardFee)),
        throwsDomain('recurrente'),
      );
      expect(() => RecurrenceRules.validate(input(amount: 0)), throwsDomain());
      expect(
        () => RecurrenceRules.validate(input(end: today.addDays(-1))),
        throwsDomain('anterior'),
      );
      expect(() => input(category: null).templateDraft, throwsDomain());
    });
  });

  group('Recordatorios', () {
    final morning = DateTime(2026, 11, 26, 8);

    CardSummary card(int balance, {bool archived = false}) => CardSummary(
      account: Account(
        id: 'visa',
        name: 'Visa',
        kind: AccountKind.creditCard,
        currencyCode: 'COP',
        openingBalance: cop(0),
        openingDate: today,
        isArchived: archived,
      ),
      details: CardDetails(
        creditLimit: cop(3000000),
        statementDay: 30,
        dueDay: 15,
      ),
      balance: cop(balance),
      pendingInstallments: const [],
    );

    test('recurrentes próximos a las 9:00; automáticos y pausados no', () {
      final reminders = ReminderPlanner.plan(
        now: morning,
        rules: [
          rule(start: d(2026, 12, 1)),
          rule(start: d(2026, 12, 2), automatic: true, description: 'Auto'),
          rule(start: d(2026, 12, 3), paused: true, description: 'Pausada'),
        ],
        cards: const [],
      );
      expect(reminders.map((r) => r.at), [DateTime(2026, 12, 1, 9)]);
      expect(reminders.single.title, 'Gasto pendiente: Arriendo');
      expect(reminders.single.body, contains(r'$1.500.000'));
    });

    test('vencidos sin confirmar: un solo aviso, hoy si aún no son las 9', () {
      final rules = [
        rule(start: d(2026, 11, 20), frequency: RecurrenceFrequency.weekly),
      ];
      final early = ReminderPlanner.plan(
        now: morning,
        rules: rules,
        cards: const [],
      );
      expect(early.first.at, DateTime(2026, 11, 26, 9));
      expect(early.first.title, contains('1 movimiento recurrente'));

      final late = ReminderPlanner.plan(
        now: DateTime(2026, 11, 26, 10),
        rules: rules,
        cards: const [],
      );
      expect(late.first.at, DateTime(2026, 11, 27, 9));
    });

    test('tarjeta: 3 días antes y el día del pago, solo si hay que pagar', () {
      final reminders = ReminderPlanner.plan(
        now: morning,
        rules: const [],
        cards: [card(-500000), card(0), card(-100000, archived: true)],
      );
      expect(reminders.map((r) => r.at), [
        DateTime(2026, 12, 12, 9),
        DateTime(2026, 12, 15, 9),
      ]);
      expect(reminders.first.body, contains(r'$500.000'));
    });

    test('cada aviso abre lo suyo: la tarjeta, Recurrentes o las copias', () {
      final reminders = ReminderPlanner.plan(
        now: morning,
        rules: [rule(start: d(2026, 12, 1))],
        cards: [card(-500000)],
        remindBackup: true,
      );
      final byKind = {for (final r in reminders) r.kind: r.target};
      expect(byKind, {
        ReminderKind.recurring: const ReminderTarget(ReminderPlace.recurring),
        ReminderKind.card: const ReminderTarget(ReminderPlace.card, 'visa'),
        ReminderKind.backup: const ReminderTarget(ReminderPlace.backups),
      });
      // Los de presupuesto abren Presupuestos.
      expect(
        const OneTimeAlert(key: 'k', title: 't', body: 'b').target,
        const ReminderTarget(ReminderPlace.budgets),
      );
    });

    test('cada clase de aviso se puede apagar', () {
      Set<ReminderKind> kinds(
        NotificationPreferences preferences, {
        bool remindBackup = true,
      }) => {
        for (final r in ReminderPlanner.plan(
          now: morning,
          rules: [rule(start: d(2026, 12, 1))],
          cards: [card(-500000)],
          preferences: preferences,
          remindBackup: remindBackup,
        ))
          r.kind,
      };
      const recurring = ReminderKind.recurring;
      const payment = ReminderKind.card;
      const backup = ReminderKind.backup;
      expect(kinds(const NotificationPreferences()), {
        recurring,
        payment,
        backup,
      });
      expect(kinds(const NotificationPreferences(), remindBackup: false), {
        recurring,
        payment,
      }, reason: 'sin nada que guardar no se recuerda la copia');
      expect(kinds(const NotificationPreferences(recurring: false)), {
        payment,
        backup,
      });
      expect(kinds(const NotificationPreferences(other: false)), {
        recurring,
        backup,
      });
      expect(kinds(const NotificationPreferences(backup: false)), {
        recurring,
        payment,
      });
    });

    test('nunca programa en el pasado; ids únicos y en orden', () {
      final reminders = ReminderPlanner.plan(
        now: DateTime(2026, 12, 13, 10),
        rules: [rule(start: d(2026, 12, 20))],
        cards: [card(-500000)],
      );
      expect(
        reminders.every((r) => r.at.isAfter(DateTime(2026, 12, 13))),
        isTrue,
      );
      expect(reminders.map((r) => r.id).toSet(), hasLength(reminders.length));
      expect(
        reminders.map((r) => r.at).toList(),
        [...reminders.map((r) => r.at)]..sort(),
      );
    });

    test('presupuesto: aviso una sola vez por mes y nivel', () {
      final warning = [status(500000, 420000)];
      final first = ReminderPlanner.budgetAlerts(warning, {});
      expect(first.single.key, 'budget:b1:2026-11:warning');
      expect(first.single.title, contains('84 %'));
      expect(
        ReminderPlanner.budgetAlerts(warning, {first.single.key}),
        isEmpty,
      );

      final exceeded = ReminderPlanner.budgetAlerts([
        status(500000, 520000),
      ], {});
      expect(exceeded.single.key, 'budget:b1:2026-11:exceeded');
      expect(exceeded.single.title, contains('Te pasaste'));
      expect(ReminderPlanner.budgetAlerts([status(500000, 1)], {}), isEmpty);
    });
  });
}

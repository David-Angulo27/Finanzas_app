import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/ledger/transaction_filter.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/domain/recurring/recurring_totals.dart';
import 'package:finanzas_app/domain/reminders/notification_preferences.dart';
import 'package:finanzas_app/domain/reminders/reminder_planner.dart';
import 'package:finanzas_app/domain/reports/reports.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 12, 10);

InterestRate monthly(int ppm) => InterestRate(ppm, InterestBasis.monthly);

Account account(String id, AccountKind kind, {String currency = 'COP'}) =>
    Account(
      id: id,
      name: id,
      kind: kind,
      currencyCode: currency,
      openingBalance: Money.zero(currency),
      openingDate: today,
    );

final accounts = {
  for (final a in [
    account('Banco', AccountKind.bank),
    account('Dólares', AccountKind.bank, currency: 'USD'),
    account('Visa', AccountKind.creditCard),
    account('Préstamo', AccountKind.bankLoan),
  ])
    a.id: a,
};

const interestCategory = Category(
  id: 'intereses',
  name: 'Intereses y comisiones',
  kind: CategoryKind.expense,
  emoji: '💸',
);

List<(String, int)> entries(TransactionDraft draft) => [
  for (final e in LedgerRules.buildEntries(
    draft,
    accounts: accounts,
    categories: const {'intereses': interestCategory},
  ))
    (e.accountId, e.amount.minor ~/ 100),
];

LoanPaymentDraft payment({
  int amount = 400000,
  int interest = 150000,
  int insurance = 10000,
  String from = 'Banco',
}) => LoanPaymentDraft(
  date: today,
  amount: cop(amount),
  fromAccountId: from,
  loanId: 'Préstamo',
  interest: cop(interest),
  insurance: cop(insurance),
  categoryId: 'intereses',
);

LoanTerms terms({
  int principal = 1000000,
  InterestRate? rate = const InterestRate(10000, InterestBasis.monthly),
  int count = 3,
  int installment = 340022,
  int insurance = 0,
  LocalDate? firstDue,
  int prior = 0,
}) => LoanTerms(
  principal: cop(principal),
  rate: rate,
  termCount: count,
  installment: cop(installment),
  insurance: cop(insurance),
  firstDue: firstDue ?? LocalDate(2027, 1, 15),
  priorPaidCount: prior,
);

Loan loan({LoanTerms? t, int pending = 1000000, int paid = 0}) => Loan(
  account: account('Préstamo', AccountKind.bankLoan),
  terms: t ?? terms(),
  pending: cop(pending),
  paidInApp: paid,
  costPaid: cop(0),
);

Matcher domainError(String text) => throwsA(
  isA<DomainException>().having((e) => e.message, 'mensaje', contains(text)),
);

void main() {
  group('La cuota fija', () {
    Money cuota(int principal, InterestRate? rate, int count, [int ins = 0]) =>
        LoanRules.installmentFor(
          principal: cop(principal),
          rate: rate,
          count: count,
          insurance: cop(ins),
        );

    test('es la de la fórmula del banco', () {
      // 10.000.000 al 2 % mensual a 12 cuotas: 945.596.
      expect(cuota(10000000, monthly(20000), 12), cop(945596));
      expect(cuota(1000000, monthly(10000), 3), cop(340022));
    });

    test('con tasa efectiva anual da lo mismo que su equivalente al mes', () {
      // 26,8242 % E.A. es 2 % mensual.
      expect(
        cuota(10000000, const InterestRate(268242, InterestBasis.annual), 12),
        cop(945596),
      );
    });

    test('sin intereses, reparte el préstamo', () {
      expect(cuota(1200000, null, 12), cop(100000));
      expect(cuota(1000000, null, 3), cop(333333));
    });

    test('incluye el seguro', () {
      expect(cuota(1200000, null, 12, 5000), cop(105000));
    });

    test('a una cuota, es el préstamo más un mes de intereses', () {
      expect(cuota(1000000, monthly(20000), 1), cop(1020000));
    });

    test('no se desborda con el plazo y el valor más grandes', () {
      final m = cuota(900000000, monthly(25000), LoanRules.maxTerm);
      expect(m > cop(22500000), isTrue);
      expect(m < cop(22600000), isTrue);
    });
  });

  group('El plan de pagos', () {
    test('cada cuota paga intereses de lo que se debe; la última ajusta', () {
      final s = loan().schedule;
      expect(s.map((i) => i.interest), [cop(10000), cop(6700), cop(3367)]);
      expect(s.map((i) => i.capital), [cop(330022), cop(333322), cop(336656)]);
      expect(s.map((i) => i.total), [cop(340022), cop(340022), cop(340023)]);
      expect(s.last.balanceAfter, cop(0));
      expect(s.map((i) => i.number), [1, 2, 3]);
      expect(LoanRules.interestOf(s, 'COP'), cop(20067));
    });

    test('el seguro es gasto, no baja la deuda', () {
      final first = loan(t: terms(installment: 345022, insurance: 5000)).next!;
      expect(first.capital, cop(330022));
      expect(first.cost, cop(15000));
      expect(first.total, cop(345022));
    });

    test('vence el mismo día de cada mes, o el último si no existe', () {
      final t = terms(count: 5, firstDue: LocalDate(2027, 1, 31));
      expect(
        [for (var n = 1; n <= 4; n++) t.dueOf(n)],
        [
          LocalDate(2027, 1, 31),
          LocalDate(2027, 2, 28),
          LocalDate(2027, 3, 31),
          LocalDate(2027, 4, 30),
        ],
      );
    });

    test('si ya iba pagando, sigue desde la cuota que falta', () {
      final l = loan(
        t: terms(count: 36, prior: 10, installment: 33214),
        pending: 760000,
      );
      expect(l.next!.number, 11);
      expect(l.next!.dueDate, LocalDate(2027, 1, 15));
      final after = loan(t: l.terms, pending: 740000, paid: 2);
      expect(after.next!.number, 13);
      expect(after.next!.dueDate, LocalDate(2027, 3, 15));
    });

    test('propone lo que se debe después de pagar unas cuotas', () {
      expect(LoanRules.pendingAfter(terms(), 0), cop(1000000));
      expect(LoanRules.pendingAfter(terms(), 1), cop(669978));
      expect(LoanRules.pendingAfter(terms(), 3), cop(0));
    });

    test('si queda deuda después del plazo, hay una última cuota', () {
      final l = loan(pending: 5000, paid: 3);
      expect(l.schedule, hasLength(1));
      expect(l.next!.capital, cop(5000));
    });

    test('con más deuda de la prevista, la última paga todo', () {
      final s = loan(pending: 1100000).schedule;
      expect(s, hasLength(3));
      expect(s.last.balanceAfter, cop(0));
    });

    test('pagado: sin próxima cuota', () {
      final l = loan(pending: 0, paid: 3);
      expect(l.isPaidOff, isTrue);
      expect(l.next, isNull);
      expect(l.schedule, isEmpty);
      expect(l.progress, 1);
      expect(l.isOverdue(today), isFalse);
    });

    test('vencida desde el día siguiente', () {
      final l = loan();
      expect(l.isOverdue(LocalDate(2027, 1, 15)), isFalse);
      expect(l.isOverdue(LocalDate(2027, 1, 16)), isTrue);
    });
  });

  group('Validar un préstamo', () {
    LoanInput input({LoanTerms? t, int? pending}) => LoanInput(
      name: 'Préstamo',
      terms: t ?? terms(),
      pending: cop(pending ?? 1000000),
      startDate: today,
    );
    void check(LoanInput i) => LoanRules.validate(i);

    test('uno correcto pasa, también sin intereses', () {
      check(input());
      check(input(t: terms(rate: null, installment: 333333)));
    });

    test('rechaza datos imposibles', () {
      expect(
        () => check(input(t: terms(principal: 0))),
        domainError('cuánto te prestaron'),
      );
      expect(() => check(input(t: terms(count: 0))), domainError('plazo'));
      expect(() => check(input(t: terms(count: 481))), domainError('plazo'));
      expect(
        () => check(input(t: terms(prior: 3))),
        domainError('cuotas pagadas'),
      );
      expect(
        () => check(input(t: terms(insurance: -1))),
        domainError('seguro'),
      );
      expect(() => check(input(pending: 0)), domainError('falta por pagar'));
      expect(
        () => check(input(pending: 1000001)),
        domainError('no puede ser más'),
      );
      expect(
        () => check(input(t: terms(rate: monthly(1000001)))),
        domainError('tasa'),
      );
    });

    test('rechaza una cuota que no alcanza para los intereses', () {
      expect(
        () => check(input(t: terms(installment: 10000))),
        domainError('nunca terminarías'),
      );
      expect(
        () => check(input(t: terms(installment: 14000, insurance: 4000))),
        domainError('nunca terminarías'),
      );
    });
  });

  group('Movimientos', () {
    test('recibir el dinero sube la cuenta y la deuda: suma cero', () {
      expect(
        entries(
          BankLoanDraft(
            date: today,
            amount: cop(1000000),
            accountId: 'Banco',
            loanId: 'Préstamo',
          ),
        ),
        [('Banco', 1000000), ('Préstamo', -1000000)],
      );
    });

    test('la cuota sale completa, pero solo el capital baja la deuda', () {
      expect(entries(payment()), [('Banco', -400000), ('Préstamo', 240000)]);
    });

    test('una cuota que es solo intereses no toca la deuda', () {
      expect(entries(payment(amount: 160000)), [('Banco', -160000)]);
    });

    test('no puede ser menor que sus intereses', () {
      expect(() => entries(payment(amount: 159999)), domainError('es más de'));
    });

    test('los intereses y el seguro no son negativos', () {
      expect(() => entries(payment(interest: -1)), domainError('negativos'));
      expect(() => entries(payment(insurance: -1)), domainError('negativos'));
    });

    test('se paga desde dinero disponible y en su moneda', () {
      expect(
        () => entries(payment(from: 'Visa')),
        domainError('dinero disponible'),
      );
      expect(() => entries(payment(from: 'Dólares')), domainError('COP'));
    });

    test('un préstamo no sirve para pagar ni recibir otra cosa', () {
      expect(
        () => entries(
          ExpenseDraft(
            date: today,
            amount: cop(1000),
            accountId: 'Préstamo',
            categoryId: 'intereses',
          ),
        ),
        domainError('No se puede pagar'),
      );
      expect(
        () => entries(
          TransferDraft(
            date: today,
            amount: cop(1000),
            fromAccountId: 'Banco',
            toAccountId: 'Préstamo',
          ),
        ),
        domainError('transferencias'),
      );
      expect(
        () => entries(
          BankLoanDraft(
            date: today,
            amount: cop(1000),
            accountId: 'Banco',
            loanId: 'Visa',
          ),
        ),
        domainError('préstamo válido'),
      );
    });

    test('no se puede pagar más de lo que se debe', () {
      void check(int balance) => LedgerRules.checkDebtBalance(
        name: 'Préstamo',
        kind: AccountKind.bankLoan,
        balance: cop(balance),
      );
      check(-5);
      check(0);
      expect(() => check(1), domainError('más de capital'));
    });

    test('el valor de una cuota no se cambia con la edición rápida', () {
      expect(
        () => payment().withChanges(amount: cop(1)),
        domainError('Editar todo'),
      );
      final moved = payment().withChanges(date: LocalDate(2026, 12, 1));
      expect(moved.date, LocalDate(2026, 12, 1));
      expect((moved as LoanPaymentDraft).interest, cop(150000));
    });
  });

  group('Qué cuenta como gasto', () {
    TransactionView view(TransactionType type, List<(String, int)> lines) =>
        TransactionView(
          id: 't',
          type: type,
          date: today,
          categoryId: 'intereses',
          categoryName: 'Intereses y comisiones',
          loanSplit: type == TransactionType.bankLoanPayment
              ? (
                  loanId: 'Préstamo',
                  kind: LoanPaymentKind.installment,
                  interest: cop(150000),
                  insurance: cop(10000),
                  newInstallment: null,
                )
              : null,
          lines: [
            for (final (id, amount) in lines)
              TransactionLine(
                accountId: id,
                accountName: id,
                amount: cop(amount),
              ),
          ],
        );
    final paid = view(TransactionType.bankLoanPayment, [
      ('Banco', -400000),
      ('Préstamo', 240000),
    ]);
    final received = view(TransactionType.bankLoan, [
      ('Préstamo', -1000000),
      ('Banco', 1000000),
    ]);
    final period = ReportRange.thisMonth.periodAt(today);

    test('de la cuota, solo los intereses y el seguro', () {
      expect(paid.amount, cop(400000));
      expect(ReportRules.spendingOf(paid), cop(160000));
      expect(
        ReportRules.byCategory(
          [paid],
          period: period,
          currencyCode: 'COP',
        ).single.amount,
        cop(160000),
      );
      expect(
        ReportRules.byAccount(
          [paid],
          period: period,
          currencyCode: 'COP',
        ).single.label,
        'Banco',
      );
      expect(TransactionSummary.of([paid]).single.expense, cop(160000));
      expect(
        BudgetRules.spent(
          [paid],
          categoryId: 'intereses',
          currencyCode: 'COP',
          month: YearMonth.of(today),
        ),
        cop(160000),
      );
    });

    test('lo que prestan no es ingreso ni gasto', () {
      expect(received.amount, cop(1000000));
      expect(ReportRules.spendingOf(received), isNull);
      expect(ReportRules.incomeOf(received), isNull);
      final total = TransactionSummary.of([received]).single;
      expect(total.income, cop(0));
      expect(total.expense, cop(0));
    });

    test('se pueden volver a editar con los mismos datos', () {
      final draft = paid.toDraft() as LoanPaymentDraft;
      expect(draft.amount, cop(400000));
      expect(draft.capital, cop(240000));
      expect(draft.fromAccountId, 'Banco');
      final loanDraft = received.toDraft() as BankLoanDraft;
      expect(loanDraft.accountId, 'Banco');
      expect(loanDraft.loanId, 'Préstamo');
    });
  });

  // $10.000.000 al 2 % mensual en 24 cuotas: $528.711 al mes.
  Loan bigLoan({
    int pending = 10000000,
    int paid = 0,
    int insurance = 0,
    RecurringPriority priority = RecurringPriority.essential,
    LocalDate? firstDue,
    int extras = 0,
    bool archived = false,
  }) => Loan(
    account: Account(
      id: 'Préstamo',
      name: 'Préstamo',
      kind: AccountKind.bankLoan,
      currencyCode: 'COP',
      openingBalance: const Money.zero('COP'),
      openingDate: today,
      isArchived: archived,
    ),
    terms: LoanTerms(
      principal: cop(10000000),
      rate: monthly(20000),
      termCount: 24,
      installment: LoanRules.installmentFor(
        principal: cop(10000000),
        rate: monthly(20000),
        count: 24,
        insurance: cop(insurance),
      ),
      insurance: cop(insurance),
      firstDue: firstDue ?? LocalDate(2027, 1, 10),
    ),
    pending: cop(pending),
    paidInApp: paid,
    paymentCount: paid + extras,
    costPaid: cop(0),
    priority: priority,
  );

  group('abono a capital', () {
    test('terminar antes: misma cuota, menos meses y menos intereses', () {
      final loan = bigLoan();
      final o = LoanRules.afterExtra(
        loan,
        cop(4000000),
        LoanExtraMode.shorterTerm,
      );
      expect(o.installment, loan.terms.installment);
      // ln(1 / (1 − 6.000.000 · 2 % / 528.711)) / ln(1,02) = 13,0 cuotas.
      expect(o.schedule, hasLength(13));
      expect(
        o.saved,
        LoanRules.interestOf(loan.schedule, 'COP') -
            LoanRules.interestOf(o.schedule, 'COP'),
      );
      expect(o.saved > cop(1800000), isTrue);
    });

    test('pagar menos: mismos meses, cuota más baja', () {
      final loan = bigLoan();
      final o = LoanRules.afterExtra(
        loan,
        cop(4000000),
        LoanExtraMode.lowerInstallment,
      );
      expect(o.schedule, hasLength(24));
      expect(o.installment, cop(317227));
      expect(o.saved.isPositive, isTrue);
      final shorter = LoanRules.afterExtra(
        loan,
        cop(4000000),
        LoanExtraMode.shorterTerm,
      );
      // Terminar antes siempre ahorra más.
      expect(shorter.saved > o.saved, isTrue);
      expect(o.schedule.last.balanceAfter.isZero, isTrue);
    });

    test('el seguro que ya no se paga también se ahorra', () {
      final loan = bigLoan(insurance: 10000);
      final o = LoanRules.afterExtra(
        loan,
        cop(4000000),
        LoanExtraMode.shorterTerm,
      );
      final interest =
          LoanRules.interestOf(loan.schedule, 'COP') -
          LoanRules.interestOf(o.schedule, 'COP');
      final fewer = loan.schedule.length - o.schedule.length;
      expect(o.saved, interest + cop(10000 * fewer));
    });

    test('pagar todo no deja cuotas', () {
      for (final mode in LoanExtraMode.values) {
        final o = LoanRules.afterExtra(bigLoan(), cop(10000000), mode);
        expect(o.schedule, isEmpty);
        expect(o.saved.isPositive, isTrue);
      }
    });

    test('nunca deja más cuotas ni una más alta, sea cual sea el valor', () {
      for (final paid in [0, 5, 20]) {
        final terms = bigLoan().terms;
        final pending = LoanRules.pendingAfter(terms, paid);
        final loan = bigLoan(pending: pending.minor ~/ 100, paid: paid);
        for (
          var amount = 1;
          amount < loan.pending.minor ~/ 100;
          amount = amount * 3 + 7777
        ) {
          for (final mode in LoanExtraMode.values) {
            final o = LoanRules.afterExtra(loan, cop(amount), mode);
            expect(o.schedule.length <= loan.schedule.length, isTrue);
            expect(o.installment <= loan.terms.installment, isTrue);
            expect(o.installment.isPositive, isTrue);
            expect(o.schedule.last.balanceAfter.isZero, isTrue);
            expect(o.saved.isNegative, isFalse);
          }
        }
      }
    });

    test('pagar menos después de haber acortado no alarga el préstamo', () {
      // Quedan 13 cuotas por un abono anterior, aunque el plazo era 24.
      final loan = bigLoan(pending: 6000000, extras: 1);
      expect(loan.installmentCount, 13);
      final o = LoanRules.afterExtra(
        loan,
        cop(1000000),
        LoanExtraMode.lowerInstallment,
      );
      expect(o.schedule.length <= 13, isTrue);
      expect(o.installment < loan.terms.installment, isTrue);
    });

    test('sin abonos, el total de cuotas es el plazo', () {
      expect(bigLoan(pending: 6000000).installmentCount, 24);
    });

    test('baja la deuda por completo y no es gasto', () {
      LoanPaymentDraft extra({int interest = 0, int? newInstallment}) =>
          LoanPaymentDraft(
            date: today,
            amount: cop(500000),
            fromAccountId: 'Banco',
            loanId: 'Préstamo',
            kind: LoanPaymentKind.extra,
            newInstallment: newInstallment == null ? null : cop(newInstallment),
            interest: cop(interest),
            insurance: cop(0),
            categoryId: 'intereses',
          );
      expect(entries(extra()), [('Banco', -500000), ('Préstamo', 500000)]);
      expect(
        () => entries(extra(interest: 1)),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => entries(extra(newInstallment: 0)),
        throwsA(isA<DomainException>()),
      );
    });
  });

  group('préstamos en Recurrentes', () {
    test('suman su próxima cuota, según sean esenciales o flexibles', () {
      final [t] = RecurringTotalsRules.monthly(
        rules: const [],
        cards: const [],
        loans: [
          bigLoan(),
          bigLoan(priority: RecurringPriority.flexible, insurance: 1000),
        ],
      );
      expect(t.essential, cop(528711));
      expect(t.flexible, cop(529711));
      expect(t.loans, t.total);
      expect(t.installments.isZero, isTrue);
    });

    test('los pagados y los archivados no cuentan', () {
      expect(
        RecurringTotalsRules.monthly(
          rules: const [],
          cards: const [],
          loans: [bigLoan(pending: 0), bigLoan(archived: true)],
        ),
        isEmpty,
      );
    });

    test('por confirmar: desde el día en que vence', () {
      final loan = bigLoan(firstDue: LocalDate(2026, 12, 10));
      expect(loan.isDue(LocalDate(2026, 12, 9)), isFalse);
      expect(loan.isDue(LocalDate(2026, 12, 10)), isTrue);
      expect(loan.isDue(LocalDate(2027, 2, 1)), isTrue);
      expect(
        bigLoan(firstDue: LocalDate(2026, 12, 10), archived: true).isDue(today),
        isFalse,
      );
      expect(
        bigLoan(pending: 0, firstDue: LocalDate(2026, 12, 10)).isDue(today),
        isFalse,
      );
    });
  });

  group('avisos de préstamos', () {
    List<String> plan(Loan loan, {bool recurring = true}) => [
      for (final r in ReminderPlanner.plan(
        now: DateTime(2026, 12, 10, 8),
        rules: const [],
        cards: const [],
        loans: [loan],
        preferences: NotificationPreferences(recurring: recurring),
      ))
        '${r.at.month}-${r.at.day} ${r.title}',
    ];

    test('al tocarlos abren el préstamo, donde se paga la cuota', () {
      final loan = bigLoan(firstDue: LocalDate(2026, 12, 20));
      final reminders = ReminderPlanner.plan(
        now: DateTime(2026, 12, 10, 8),
        rules: const [],
        cards: const [],
        loans: [loan],
      );
      expect(reminders, isNotEmpty);
      expect(reminders.map((r) => r.target).toSet(), {
        ReminderTarget(ReminderPlace.loan, loan.id),
      });
    });

    test('tres días antes y el mismo día', () {
      expect(plan(bigLoan(firstDue: LocalDate(2026, 12, 20))), [
        '12-17 La cuota de Préstamo vence en 3 días',
        '12-20 Hoy vence la cuota de Préstamo',
      ]);
    });

    test('la vencida se recuerda una sola vez', () {
      expect(plan(bigLoan(firstDue: LocalDate(2026, 12, 1))), [
        '12-10 Tienes vencida la cuota de Préstamo',
      ]);
    });

    test('se apagan con los de los recurrentes', () {
      final loan = bigLoan(firstDue: LocalDate(2026, 12, 20));
      expect(plan(loan, recurring: false), isEmpty);
      expect(plan(bigLoan(archived: true)), isEmpty);
    });
  });
}

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/card_cycle.dart';
import 'package:finanzas_app/domain/cards/cash_advance.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/calendar_event.dart';
import 'package:finanzas_app/domain/reports/reports.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);

/// Reglas de los avances de tarjeta (D100).
void main() {
  final today = d(2026, 11, 26);
  // Corte el 30, pago el 15 del mes siguiente.
  final cycle = CardCycle(statementDay: 30, dueDay: 15);

  Account account(String id, AccountKind kind, {String code = 'COP'}) =>
      Account(
        id: id,
        name: id,
        kind: kind,
        currencyCode: code,
        openingBalance: Money.zero(code),
        openingDate: today,
      );

  final accounts = {
    'visa': account('visa', AccountKind.creditCard),
    'banco': account('banco', AccountKind.bank),
    'usd': account('usd', AccountKind.wallet, code: 'USD'),
    'deuda': account('deuda', AccountKind.personPayable),
  };

  CashAdvanceDraft advance({
    String to = 'banco',
    int amount = 500000,
    int installments = 12,
    CurrencyExchange? exchange,
  }) => CashAdvanceDraft(
    date: today,
    amount: cop(amount),
    cardId: 'visa',
    toAccountId: to,
    installments: installments,
    exchange: exchange,
  );

  group('partidas', () {
    test('la deuda de la tarjeta sube y la cuenta recibe lo mismo: suma '
        'cero', () {
      final entries = LedgerRules.buildEntries(
        advance(),
        accounts: accounts,
        categories: const {},
      );
      expect(
        [for (final e in entries) (e.accountId, e.amount)],
        [('visa', cop(-500000)), ('banco', cop(500000))],
      );
      expect(TransactionType.cashAdvance.isMove, isTrue);
    });

    test('a una cuenta en otra moneda, con la tasa explícita', () {
      final usd = Money.major(125, 'USD');
      final entries = LedgerRules.buildEntries(
        advance(
          to: 'usd',
          exchange: CurrencyExchange.fromTotals(cop(500000), usd),
        ),
        accounts: accounts,
        categories: const {},
      );
      expect(entries.last.amount, usd);
      // Sin tasa no se asume ninguna equivalencia.
      expect(
        () => LedgerRules.buildEntries(
          advance(to: 'usd'),
          accounts: accounts,
          categories: const {},
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('no llega a una deuda ni sale de una cuenta que no es tarjeta', () {
      expect(
        () => LedgerRules.buildEntries(
          advance(to: 'deuda'),
          accounts: accounts,
          categories: const {},
        ),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => LedgerRules.buildEntries(
          CashAdvanceDraft(
            date: today,
            amount: cop(1000),
            cardId: 'banco',
            toAccountId: 'banco',
          ),
          accounts: accounts,
          categories: const {},
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('las cuotas van de 1 a 72', () {
      for (final n in [0, 73]) {
        expect(
          () => LedgerRules.buildEntries(
            advance(installments: n),
            accounts: accounts,
            categories: const {},
          ),
          throwsA(isA<DomainException>()),
        );
      }
    });
  });

  group('comisión', () {
    test('cobrada por la tarjeta: la cuenta recibe todo', () {
      final input = CashAdvanceInput(advance: advance(), fee: cop(15000))
        ..validate();
      expect(input.received, cop(500000));
    });

    test('descontada: la cuenta recibe el avance menos la comisión', () {
      final input = CashAdvanceInput(
        advance: advance(),
        fee: cop(15000),
        feeMode: AdvanceFeeMode.deducted,
      )..validate();
      expect(input.received, cop(485000));
    });

    test('descontada no puede ser todo el avance ni ir con otra moneda', () {
      expect(
        () => CashAdvanceInput(
          advance: advance(amount: 10000),
          fee: cop(10000),
          feeMode: AdvanceFeeMode.deducted,
        ).validate(),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => CashAdvanceInput(
          advance: advance(
            to: 'usd',
            exchange: CurrencyExchange.fromTotals(
              cop(500000),
              Money.major(125, 'USD'),
            ),
          ),
          fee: cop(15000),
          feeMode: AdvanceFeeMode.deducted,
        ).validate(),
        throwsA(isA<DomainException>()),
      );
    });

    test('va en la moneda de la tarjeta y es positiva', () {
      expect(
        () => CashAdvanceInput(
          advance: advance(),
          fee: Money.major(5, 'USD'),
        ).validate(),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => CashAdvanceInput(advance: advance(), fee: cop(0)).validate(),
        throwsA(isA<DomainException>()),
      );
    });
  });

  group('simulación', () {
    test('sin intereses: el capital se reparte y el total es el avance más '
        'la comisión', () {
      final s = CashAdvanceSimulation.of(
        amount: cop(1200000),
        date: today,
        installments: 12,
        cycle: cycle,
        fee: cop(15000),
      );
      expect(s.rows, hasLength(12));
      expect(s.rows.first.dueDate, d(2026, 12, 15));
      expect(s.rows.last.dueDate, d(2027, 11, 15));
      expect(s.rows.first.total, cop(100000));
      expect(s.principal, cop(1200000));
      expect(s.interest, cop(0));
      expect(s.totalPaid, cop(1215000));
      expect(s.cost, cop(15000));
    });

    test('con 2 % mensual: interés sobre lo que falta, cuota a cuota', () {
      final s = CashAdvanceSimulation.of(
        amount: cop(300000),
        date: today,
        installments: 3,
        cycle: cycle,
        terms: InstallmentTerms(
          rate: InterestRate.tryParse('2', InterestBasis.monthly),
        ),
      );
      expect(
        [for (final r in s.rows) r.interest],
        [cop(6000), cop(4000), cop(2000)],
      );
      expect(s.rows.first.total, cop(106000));
      expect(s.totalPaid, cop(312000));
    });

    test('no asume 36 cuotas: usa las que se escriben', () {
      final s = CashAdvanceSimulation.of(
        amount: cop(100000),
        date: today,
        installments: 1,
        cycle: cycle,
      );
      expect(s.rows.single.principal, cop(100000));
    });
  });

  InstallmentPlanView plan({bool advance = true, int paid = 0}) =>
      InstallmentPlanView(
        id: 'p',
        cardId: 'visa',
        cardName: 'Visa',
        purchaseDate: today,
        total: cop(300000),
        transactionId: 'tx',
        isAdvance: advance,
        description: 'Arriendo',
        installments: [
          for (var i = 1; i <= 3; i++)
            InstallmentView(
              id: 'i$i',
              number: i,
              dueDate: [d(2026, 12, 15), d(2027, 1, 15), d(2027, 2, 15)][i - 1],
              principal: cop(100000),
              isPaid: i <= paid,
            ),
        ],
      );

  test('calendario: las cuotas que faltan, hasta la última (D98)', () {
    final event = CalendarEvents.forPlan(plan(paid: 1), includeAmount: false)!;
    expect(event.title, 'Cuota: Arriendo');
    expect(event.date, d(2027, 1, 15));
    expect(event.recurrence?.toRRule(), contains('UNTIL=20270215'));
    expect(CalendarEvents.forPlan(plan(paid: 3), includeAmount: false), isNull);
  });

  test('informe: lo recibido no es ingreso; comisiones y lo que falta '
      'aparte', () {
    TransactionView tx(
      String id,
      TransactionType type,
      int amount, {
      String? feeOf,
      String account = 'visa',
    }) => TransactionView(
      id: id,
      type: type,
      date: today,
      feeOfId: feeOf,
      lines: [
        TransactionLine(
          accountId: account,
          accountName: account,
          amount: cop(-amount),
        ),
        if (type == TransactionType.cashAdvance)
          TransactionLine(
            accountId: 'banco',
            accountName: 'banco',
            amount: cop(amount),
          ),
      ],
    );
    final txs = [
      tx('a', TransactionType.cashAdvance, 300000),
      tx('f', TransactionType.cardFee, 15000, feeOf: 'a'),
    ];
    final totals = ReportRules.advances(
      txs,
      [plan(paid: 1), plan(advance: false)],
      period: ReportPeriod(YearMonth(2026, 11), YearMonth(2026, 11)),
      currencyCode: 'COP',
    );
    expect(totals.received, cop(300000));
    expect(totals.fees, cop(15000));
    expect(totals.pending, cop(200000));
    expect(totals.paidInstallments, 1);
    expect(totals.pendingInstallments, 2);
    expect(totals.pendingByCard, {'Visa': cop(200000)});
    expect(ReportRules.incomeOf(txs.first), isNull);
  });
}

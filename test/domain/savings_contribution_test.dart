import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/data/io/transaction_export.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/calendar_event.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/domain/reports/reports.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);

/// Aporte fijo a ahorros y frecuencia quincenal (D101).
void main() {
  const q = RecurrenceFrequency.semimonthly;

  group('quincenal', () {
    test('va del 15 al último día del mes, también en febrero', () {
      LocalDate next(LocalDate date) => RecurrenceRules.next(date, q, date);
      expect(next(d(2027, 1, 10)), d(2027, 1, 15));
      expect(next(d(2027, 1, 15)), d(2027, 1, 31));
      expect(next(d(2027, 1, 31)), d(2027, 2, 15));
      expect(next(d(2027, 2, 15)), d(2027, 2, 28));
      expect(next(d(2027, 2, 28)), d(2027, 3, 15));
      expect(next(d(2028, 2, 15)), d(2028, 2, 29));
      expect(next(d(2027, 4, 15)), d(2027, 4, 30));
      expect(next(d(2027, 12, 31)), d(2028, 1, 15));
    });

    test('empieza en el primer 15 o fin de mes desde la fecha elegida', () {
      expect(RecurrenceRules.aligned(d(2027, 1, 3), q), d(2027, 1, 15));
      expect(RecurrenceRules.aligned(d(2027, 1, 15), q), d(2027, 1, 15));
      expect(RecurrenceRules.aligned(d(2027, 1, 20), q), d(2027, 1, 31));
      expect(RecurrenceRules.aligned(d(2027, 2, 28), q), d(2027, 2, 28));
      // Las demás frecuencias empiezan el día elegido.
      expect(
        RecurrenceRules.aligned(d(2027, 1, 3), RecurrenceFrequency.monthly),
        d(2027, 1, 3),
      );
      expect(
        RecurrenceRules.firstOnOrAfter(d(2027, 1, 3), q, d(2027, 1, 20)),
        d(2027, 1, 31),
      );
      expect(
        RecurrenceRules.nextAfterSave(
          current: null,
          startDate: d(2027, 1, 3),
          frequency: q,
          isAutomatic: false,
          today: d(2027, 1, 3),
        ),
        d(2027, 1, 15),
      );
    });

    test('cuenta 24 veces al año y tiene su propio nombre', () {
      expect(q.perYear, 24);
      expect(q.halfPeriodDays, 7);
      expect(q.label, contains('Quincenal'));
      expect(RecurrenceFrequency.biweekly.perYear, 26);
    });

    test('en el calendario: el 15 y el último día, sin repetir si el '
        'calendario no entiende el fin de mes', () {
      final rule = RecurringRule(
        id: 'r',
        type: TransactionType.expense,
        amount: cop(50000),
        accountId: 'bank',
        categoryId: 'c',
        description: 'Cuota',
        frequency: q,
        startDate: d(2027, 1, 15),
        nextDate: d(2027, 1, 15),
      );
      expect(
        CalendarEvents.recurrenceOf(rule).toRRule(),
        'FREQ=MONTHLY;BYMONTHDAY=15,-1',
      );
      expect(CalendarEvents.needsMonthEnd(rule), isTrue);
      final event = CalendarEvents.forRule(rule, includeAmount: false);
      expect(event.recurrence, equals(null));
      expect(event.repeatNote, isNotEmpty);
    });
  });

  group('aporte a ahorros', () {
    RecurringInput input({
      TransactionType type = TransactionType.transfer,
      bool automatic = false,
      String? name = 'Viaje',
      RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
    }) => RecurringInput(
      type: type,
      amount: cop(100000),
      accountId: 'bank',
      toAccountId: 'piggy',
      categoryId: type == TransactionType.transfer ? null : 'c',
      description: name,
      frequency: frequency,
      startDate: d(2027, 1, 15),
      isAutomatic: automatic,
      isSavings: true,
    );

    test('es una transferencia semanal, quincenal o mensual, con nombre y '
        'nunca automática', () {
      for (final f in RecurrenceRules.savingsFrequencies) {
        RecurrenceRules.validate(input(frequency: f));
      }
      final invalid = [
        input(type: TransactionType.expense),
        input(automatic: true),
        input(name: null),
        input(name: '   '),
        input(frequency: RecurrenceFrequency.biweekly),
        input(frequency: RecurrenceFrequency.yearly),
      ];
      for (final i in invalid) {
        expect(
          () => RecurrenceRules.validate(i),
          throwsA(isA<DomainException>()),
        );
      }
    });

    test('el constructor de ahorro arma la transferencia', () {
      final i = RecurringInput.savings(
        amount: cop(100000),
        fromAccountId: 'bank',
        toAccountId: 'piggy',
        name: 'Colchón',
        frequency: q,
        firstDate: d(2027, 1, 15),
      );
      expect(i.type, TransactionType.transfer);
      expect(i.isSavings, isTrue);
      expect(i.isAutomatic, isFalse);
      expect(i.templateDraft, isA<TransferDraft>());
    });

    TransactionView tx(
      String id,
      int amount, {
      bool savings = true,
      LocalDate? date,
      String to = 'Ahorros',
      TransactionType type = TransactionType.transfer,
    }) => TransactionView(
      id: id,
      type: type,
      date: date ?? d(2027, 1, 15),
      isSavings: savings,
      lines: [
        TransactionLine(
          accountId: 'bank',
          accountName: 'Bancolombia',
          amount: cop(-amount),
        ),
        if (type == TransactionType.transfer)
          TransactionLine(accountId: to, accountName: to, amount: cop(amount)),
      ],
    );

    test('informe: solo lo confirmado del período, por cuenta de destino', () {
      final txs = [
        tx('a', 100000),
        tx('b', 50000, to: 'Viaje'),
        tx('c', 70000, savings: false),
        tx('d', 100000, date: d(2026, 12, 15)),
        tx('e', 30000, type: TransactionType.expense, savings: false),
      ];
      final totals = ReportRules.savings(
        txs,
        period: ReportPeriod(YearMonth(2027, 1), YearMonth(2027, 1)),
        currencyCode: 'COP',
      );
      expect(totals.total, cop(150000));
      expect(totals.count, 2);
      expect(totals.byAccount, {'Ahorros': cop(100000), 'Viaje': cop(50000)});
      expect(
        ReportRules.savings(
          txs,
          period: ReportPeriod(YearMonth(2027, 2), YearMonth(2027, 2)),
          currencyCode: 'COP',
        ).isEmpty,
        isTrue,
      );
    });

    test('la exportación lo marca "Aporte a ahorros"', () {
      final rows = TransactionExport.rows([
        tx('a', 100000),
        tx('b', 5, savings: false),
      ]);
      expect(rows[1][1], 'Aporte a ahorros');
      expect(rows[1][5], 'Ahorros');
      expect(rows[2][1], TransactionType.transfer.label);
    });
  });
}

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/exchange_rate.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/calendar_event.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

LocalDate d(int y, int m, int day) => LocalDate(y, m, day);

RecurringRule rule({
  LocalDate? start,
  LocalDate? next,
  LocalDate? end,
  RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
  TransactionType type = TransactionType.expense,
  String? description = 'Arriendo',
  bool paused = false,
  CurrencyExchange? exchange,
}) => RecurringRule(
  id: 'r',
  type: type,
  amount: Money.major(1500000, 'COP'),
  exchange: exchange,
  accountId: 'bank',
  accountName: 'Bancolombia Ahorros',
  categoryId: 'home',
  categoryName: 'Hogar',
  description: description,
  frequency: frequency,
  startDate: start ?? d(2026, 12, 5),
  nextDate: next ?? start ?? d(2027, 1, 5),
  endDate: end,
  isPaused: paused,
);

String? rrule(RecurringRule r) => CalendarEvents.recurrenceOf(r).toRRule();

void main() {
  group('Agregar al calendario (D86)', () {
    test('el título dice "Pago:" y el nombre; la fecha es la del próximo '
        'pago', () {
      final event = CalendarEvents.forRule(rule(), includeAmount: false);
      expect(event.title, 'Pago: Arriendo');
      expect(event.date, d(2027, 1, 5));
    });

    test('sin descripción, el nombre es el de la categoría', () {
      final event = CalendarEvents.forRule(
        rule(description: null),
        includeAmount: false,
      );
      expect(event.title, 'Pago: Hogar');
    });

    test('el monto solo va si se pide', () {
      final without = CalendarEvents.forRule(rule(), includeAmount: false);
      final with_ = CalendarEvents.forRule(rule(), includeAmount: true);
      expect(without.description, isNot(contains(r'$')));
      expect(with_.description, contains(r'Monto: $1.500.000'));
    });

    test('un pago en dólares va con lo que cobran en dólares', () {
      final netflix = rule(
        exchange: CurrencyExchange(
          original: const Money(2000, 'USD'),
          rate: ExchangeRate.tryParse('4.100', 'USD', 'COP')!,
        ),
      );
      final event = CalendarEvents.forRule(netflix, includeAmount: true);
      expect(event.description, contains(r'US$20'));
    });

    test('nunca lleva la cuenta, la tarjeta ni el banco', () {
      final event = CalendarEvents.forRule(rule(), includeAmount: true);
      final text = event.toMap().toString();
      expect(text, isNot(contains('Bancolombia')));
      expect(text, isNot(contains('bank')));
    });

    test('solo en gastos activos', () {
      expect(CalendarEvents.canAdd(rule()), isTrue);
      expect(
        CalendarEvents.canAdd(rule(type: TransactionType.income)),
        isFalse,
      );
      expect(
        CalendarEvents.canAdd(rule(type: TransactionType.transfer)),
        isFalse,
      );
      expect(CalendarEvents.canAdd(rule(paused: true)), isFalse);
      expect(
        CalendarEvents.canAdd(rule(next: d(2027, 2, 5), end: d(2027, 1, 31))),
        isFalse,
      );
    });
  });

  group('Cómo se repite el evento', () {
    test('cada frecuencia de la app', () {
      final expected = {
        RecurrenceFrequency.weekly: 'FREQ=WEEKLY;BYDAY=TU',
        RecurrenceFrequency.biweekly: 'FREQ=WEEKLY;INTERVAL=2;BYDAY=TU',
        RecurrenceFrequency.monthly: 'FREQ=MONTHLY;BYMONTHDAY=5',
        RecurrenceFrequency.bimonthly: 'FREQ=MONTHLY;INTERVAL=2;BYMONTHDAY=5',
        RecurrenceFrequency.quarterly: 'FREQ=MONTHLY;INTERVAL=3;BYMONTHDAY=5',
        RecurrenceFrequency.semiannual: 'FREQ=MONTHLY;INTERVAL=6;BYMONTHDAY=5',
        RecurrenceFrequency.yearly: 'FREQ=YEARLY;BYMONTH=12;BYMONTHDAY=5',
      };
      for (final MapEntry(key: f, value: text) in expected.entries) {
        expect(rrule(rule(frequency: f)), text, reason: f.label);
      }
    });

    test('con fecha final, termina ese día', () {
      expect(
        rrule(rule(end: d(2027, 12, 31))),
        'FREQ=MONTHLY;BYMONTHDAY=5;UNTIL=20271231',
      );
    });

    test('el 31 cae el último día en los meses más cortos, como en la app', () {
      final r = rule(start: d(2027, 1, 31), next: d(2027, 4, 30));
      expect(CalendarEvents.needsMonthEnd(r), isTrue);
      expect(rrule(r), 'FREQ=MONTHLY;BYMONTHDAY=28,29,30,31;BYSETPOS=-1');
      // Y el evento empieza el próximo pago, no el día de inicio.
      expect(
        CalendarEvents.forRule(r, includeAmount: false).date,
        d(2027, 4, 30),
      );
    });

    test('el 29 y el 30 también', () {
      expect(
        rrule(rule(start: d(2027, 1, 29))),
        'FREQ=MONTHLY;BYMONTHDAY=28,29;BYSETPOS=-1',
      );
      expect(
        rrule(rule(start: d(2027, 1, 30), end: d(2027, 6, 30))),
        'FREQ=MONTHLY;BYMONTHDAY=28,29,30;BYSETPOS=-1;UNTIL=20270630',
      );
    });

    test('si todos sus meses tienen ese día, se repite sin más', () {
      // Cada 6 meses desde el 31 de enero: enero y julio tienen 31.
      final r = rule(
        start: d(2027, 1, 31),
        frequency: RecurrenceFrequency.semiannual,
      );
      expect(CalendarEvents.needsMonthEnd(r), isFalse);
      expect(rrule(r), 'FREQ=MONTHLY;INTERVAL=6;BYMONTHDAY=31');
    });

    test('el 29 de febrero, cada año, cae el 28 si no es bisiesto', () {
      final r = rule(
        start: d(2028, 2, 29),
        frequency: RecurrenceFrequency.yearly,
      );
      expect(rrule(r), 'FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=28,29;BYSETPOS=-1');
    });

    test('las semanales no dependen del día del mes', () {
      final r = rule(
        start: d(2027, 1, 31),
        frequency: RecurrenceFrequency.weekly,
      );
      expect(CalendarEvents.needsMonthEnd(r), isFalse);
      expect(rrule(r), 'FREQ=WEEKLY;BYDAY=SU');
    });

    test('si el calendario no entiende el fin de mes, va una sola vez y '
        'se avisa', () {
      final r = rule(start: d(2027, 1, 31));
      final event = CalendarEvents.forRule(
        r,
        includeAmount: false,
        monthEndRepeats: false,
      );
      expect(event.recurrence, isNull);
      expect(event.repeatNote, contains('desde tu calendario'));
      // Los demás pagos se siguen repitiendo.
      final normal = CalendarEvents.forRule(
        rule(),
        includeAmount: false,
        monthEndRepeats: false,
      );
      expect(normal.recurrence?.toRRule(), 'FREQ=MONTHLY;BYMONTHDAY=5');
      expect(normal.repeatNote, isNull);
    });
  });
}

import '../../core/local_date.dart';
import '../../core/money/money_formatter.dart';
import '../cards/card.dart';
import '../ledger/transaction.dart';
import '../loans/loan.dart';
import 'recurring.dart';

/// Cómo se repite un evento del calendario (RFC 5545, como lo entienden
/// Google Calendar, el calendario del teléfono y el de iPhone). El día va
/// siempre escrito (BYDAY, BYMONTHDAY, BYMONTH): sin él, el calendario de
/// Xiaomi muestra "cada mes el primer domingo" (probado el 20-dic-2026).
final class CalendarRecurrence {
  const CalendarRecurrence({
    required this.frequency,
    this.interval = 1,
    this.byMonth,
    this.byMonthDays = const [],
    this.byDay,
    this.bySetPosition,
    this.until,
  });

  /// `WEEKLY`, `MONTHLY` o `YEARLY`.
  final String frequency;
  final int interval;

  /// Mes del año (1-12), en las anuales.
  final int? byMonth;

  /// Días del mes candidatos; con [bySetPosition] -1 se toma el último que
  /// exista en cada mes ("el 31, o el último día si el mes es más corto").
  final List<int> byMonthDays;

  /// Día de la semana en las semanales: `MO`, `TU`… `SU`.
  final String? byDay;
  final int? bySetPosition;

  /// Último día en que puede ocurrir (incluido).
  final LocalDate? until;

  /// La regla en texto, p. ej. `FREQ=MONTHLY;INTERVAL=2;UNTIL=20271231`.
  String toRRule() => [
    'FREQ=$frequency',
    if (interval != 1) 'INTERVAL=$interval',
    if (byMonth != null) 'BYMONTH=$byMonth',
    if (byMonthDays.isNotEmpty) 'BYMONTHDAY=${byMonthDays.join(',')}',
    if (byDay != null) 'BYDAY=$byDay',
    if (bySetPosition != null) 'BYSETPOS=$bySetPosition',
    // Evento de todo el día: la fecha final va sin hora.
    if (until case final u?) 'UNTIL=${u.toIso().replaceAll('-', '')}',
  ].join(';');

  Map<String, Object?> toMap() => {
    'rrule': toRRule(),
    'frequency': frequency,
    'interval': interval,
    'byMonth': byMonth,
    'byMonthDays': byMonthDays,
    'byDay': byDay,
    'bySetPosition': bySetPosition,
    'until': until?.toIso(),
  };
}

/// Evento que la app de calendario del teléfono recibe ya lleno (D86). La
/// persona lo revisa y decide si lo guarda: Hoymoni no lee ni escribe el
/// calendario.
final class CalendarEventDraft {
  const CalendarEventDraft({
    required this.title,
    required this.description,
    required this.date,
    this.recurrence,
    this.repeatNote,
  });

  final String title;
  final String description;

  /// Día del pago; el evento es de todo el día.
  final LocalDate date;

  /// `null`: un solo evento.
  final CalendarRecurrence? recurrence;

  /// Aviso para la persona si el evento no se pudo repetir igual que el pago.
  final String? repeatNote;

  Map<String, Object?> toMap() => {
    'title': title,
    'description': description,
    'date': date.toIso(),
    'recurrence': recurrence?.toMap(),
  };
}

abstract final class CalendarEvents {
  /// Si los calendarios respetan "el último día del mes" (BYSETPOS). Si no,
  /// los pagos del 29, 30 o 31 en meses más cortos van como un solo evento.
  /// Probado el 20-dic-2026: el calendario de Xiaomi muestra "cada mes el 28,
  /// 29, 30, 31" (no entiende BYSETPOS), así que van sin repetición.
  static const monthEndRepeats = false;

  /// Solo los gastos son pagos (D86).
  static bool canAdd(RecurringRule rule) =>
      rule.type == TransactionType.expense && rule.isActive;

  /// El evento del próximo pago de [rule]. El monto solo si [includeAmount];
  /// nunca cuentas, tarjetas ni bancos.
  static CalendarEventDraft forRule(
    RecurringRule rule, {
    required bool includeAmount,
    bool monthEndRepeats = CalendarEvents.monthEndRepeats,
  }) {
    final amount = rule.exchange?.original ?? rule.amount;
    final repeats = monthEndRepeats || !needsMonthEnd(rule);
    return CalendarEventDraft(
      title: 'Pago: ${rule.title}',
      description: [
        'Recordatorio de Hoymoni.',
        if (includeAmount) 'Monto: ${MoneyFormatter.format(amount)}',
      ].join('\n'),
      date: rule.nextDate,
      recurrence: repeats ? recurrenceOf(rule) : null,
      repeatNote: repeats ? null : _monthEndNote,
    );
  }

  /// La repetición de [rule], igual a la de la app: las mensuales conservan
  /// el día de la fecha de inicio y, si el mes es más corto, caen en su
  /// último día ([RecurrenceRules.next]).
  static CalendarRecurrence recurrenceOf(RecurringRule rule) {
    final f = rule.frequency;
    final until = rule.endDate;
    if (f == RecurrenceFrequency.semimonthly) {
      return CalendarRecurrence(
        frequency: 'MONTHLY',
        byMonthDays: const [15, -1],
        until: until,
      );
    }
    if (f.months == 0) {
      return CalendarRecurrence(
        frequency: 'WEEKLY',
        interval: f.days ~/ 7,
        byDay: _weekdays[rule.nextDate.toDateTime().weekday - 1],
        until: until,
      );
    }
    final yearly = f.months % 12 == 0;
    final day = rule.startDate.day;
    final monthEnd = needsMonthEnd(rule);
    return CalendarRecurrence(
      frequency: yearly ? 'YEARLY' : 'MONTHLY',
      interval: yearly ? f.months ~/ 12 : f.months,
      byMonth: yearly ? rule.startDate.month : null,
      byMonthDays: monthEnd ? [for (var d = 28; d <= day; d++) d] : [day],
      bySetPosition: monthEnd ? -1 : null,
      until: until,
    );
  }

  /// Algún mes en que cae el pago tiene menos días que el de la fecha de
  /// inicio (p. ej. el 31 en abril, o el 29 de febrero).
  /// Las quincenales siempre: caen el último día de cada mes (D101).
  static bool needsMonthEnd(RecurringRule rule) {
    if (rule.frequency == RecurrenceFrequency.semimonthly) return true;
    final months = rule.frequency.months;
    final start = rule.startDate;
    if (months == 0 || start.day < 29) return false;
    for (var k = 0; k < 12; k++) {
      final month = (start.month - 1 + k * months) % 12 + 1;
      // Febrero cuenta con 28: la mayoría de los años no es bisiesto.
      if (_daysIn(month) < start.day) return true;
    }
    return false;
  }

  /// La cuota de [loan] (D98): cada mes el día de su primera cuota, hasta la
  /// última. El monto, la cuota de ahora, solo si [includeAmount]. `null` si
  /// ya se pagó todo.
  static CalendarEventDraft? forLoan(
    Loan loan, {
    required bool includeAmount,
    bool monthEndRepeats = CalendarEvents.monthEndRepeats,
  }) {
    final next = loan.next;
    if (next == null || !loan.isActive) return null;
    final day = loan.terms.firstDue.day;
    final last = loan.lastDue;
    // La última es la de ahora: un solo evento.
    final single = last == null || !last.isAfter(next.dueDate);
    return _monthly(
      title: 'Cuota: ${loan.name}',
      amount: includeAmount
          ? MoneyFormatter.format(loan.terms.installment)
          : null,
      date: next.dueDate,
      day: day,
      until: last,
      single: single,
      monthEndRepeats: monthEndRepeats,
    );
  }

  /// El pago de [card] (D98): cada mes su día de pago, sin fecha final. Sin
  /// monto: cambia cada mes según lo que se compre.
  static CalendarEventDraft forCard(
    CardSummary card,
    LocalDate today, {
    bool monthEndRepeats = CalendarEvents.monthEndRepeats,
  }) => _monthly(
    title: 'Pago: ${card.account.name}',
    amount: null,
    date: card.nextDue(today),
    day: card.details.dueDay,
    until: null,
    single: false,
    monthEndRepeats: monthEndRepeats,
  );

  /// Las cuotas de un avance (D100): cada mes el día de pago de la tarjeta,
  /// hasta la última. El monto, la próxima cuota con su interés estimado,
  /// solo si se pide. `null` si ya está pagado.
  static CalendarEventDraft? forPlan(
    InstallmentPlanView plan, {
    required bool includeAmount,
    bool monthEndRepeats = CalendarEvents.monthEndRepeats,
  }) {
    final next = plan.nextPending;
    if (next == null) return null;
    final last = plan.installments.last.dueDate;
    // En un mes corto la fecha se corre: el día pedido es el mayor.
    final day = plan.installments
        .map((i) => i.dueDate.day)
        .reduce((a, b) => a > b ? a : b);
    return _monthly(
      title: 'Cuota: ${plan.title}',
      amount: includeAmount ? MoneyFormatter.format(plan.nextAmount) : null,
      date: next.dueDate,
      day: day,
      until: last,
      single: !last.isAfter(next.dueDate),
      monthEndRepeats: monthEndRepeats,
    );
  }

  /// Si el día [day] no existe en algún mes (29, 30 o 31).
  static bool dayNeedsMonthEnd(int day) => day >= 29;

  static CalendarEventDraft _monthly({
    required String title,
    required String? amount,
    required LocalDate date,
    required int day,
    required LocalDate? until,
    required bool single,
    required bool monthEndRepeats,
  }) {
    final monthEnd = dayNeedsMonthEnd(day);
    final repeats = !single && (monthEndRepeats || !monthEnd);
    return CalendarEventDraft(
      title: title,
      description: [
        'Recordatorio de Hoymoni.',
        if (amount != null) 'Monto: $amount',
      ].join('\n'),
      date: date,
      recurrence: repeats
          ? CalendarRecurrence(
              frequency: 'MONTHLY',
              byMonthDays: monthEnd
                  ? [for (var d = 28; d <= day; d++) d]
                  : [day],
              bySetPosition: monthEnd ? -1 : null,
              until: until,
            )
          : null,
      repeatNote: single || repeats ? null : _monthEndNote,
    );
  }

  static const _monthEndNote =
      'Como este pago cae a fin de mes, el evento no se repite. Puedes '
      'hacer que se repita desde tu calendario.';

  static const _weekdays = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];

  static int _daysIn(int month) => DateTime.utc(2027, month + 1, 0).day;
}

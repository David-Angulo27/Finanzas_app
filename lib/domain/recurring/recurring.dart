import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../cards/card_cycle.dart';
import '../errors.dart';
import '../ledger/transaction.dart';

enum RecurrenceFrequency {
  weekly('Semanal', days: 7),
  biweekly('Cada 2 semanas', days: 14),

  /// El 15 y el último día de cada mes, como se paga la quincena (D101). Sus
  /// [days] solo cuentan para [perYear] y [halfPeriodDays]: las fechas salen
  /// de [RecurrenceRules.next].
  semimonthly('Quincenal (15 y fin de mes)', days: 15),
  monthly('Mensual', months: 1),
  bimonthly('Bimestral', months: 2),
  quarterly('Trimestral', months: 3),
  semiannual('Semestral', months: 6),
  yearly('Anual', months: 12);

  const RecurrenceFrequency(this.label, {this.days = 0, this.months = 0});

  final String label;
  final int days;
  final int months;

  /// Veces que ocurre en un año (52 semanas, 26 cada 2 semanas, 24
  /// quincenas o 12 / meses).
  /// Sirve para expresar un compromiso como su equivalente mensual.
  int get perYear => months == 0 ? 364 ~/ days : 12 ~/ months;

  /// La mitad del tiempo entre dos ocurrencias: un pago a menos días de una
  /// fecha es de esa fecha, y no de la anterior ni de la siguiente.
  int get halfPeriodDays => (months == 0 ? days : months * 30) ~/ 2;
}

/// Qué tan obligatorio es un gasto recurrente (D61).
enum RecurringPriority {
  /// Hay que pagarlo sí o sí: arriendo, servicios, cuota de manejo.
  essential('Esencial'),

  /// Se puede reducir o quitar si hace falta: suscripciones, salidas.
  flexible('Flexible');

  const RecurringPriority(this.label);

  final String label;
}

/// Pago o ingreso que se repite (arriendo, salario, suscripción, ahorro).
///
/// Por defecto cada ocurrencia queda PENDIENTE hasta que el usuario la
/// confirma (el importe real puede variar) o la omite. Las reglas automáticas
/// se registran solas al abrir la app.
final class RecurringRule {
  const RecurringRule({
    required this.id,
    required this.type,
    required this.amount,
    required this.accountId,
    required this.frequency,
    required this.startDate,
    required this.nextDate,
    this.toAccountId,
    this.categoryId,
    this.description,
    this.endDate,
    this.isAutomatic = false,
    this.isPaused = false,
    this.priority = RecurringPriority.essential,
    this.isSavings = false,
    this.exchange,
    this.debitCardId,
    this.debitCardLabel,
    this.accountName,
    this.toAccountName,
    this.categoryName,
    this.categoryEmoji,
  });

  final String id;
  final TransactionType type;

  /// En la moneda de la cuenta.
  final Money amount;

  /// Si se cobra en otra moneda (una suscripción en dólares, D67).
  final CurrencyExchange? exchange;

  /// Gasto: cuenta que paga · ingreso: recibe · transferencia: origen.
  final String accountId;
  final String? toAccountId;
  final String? categoryId;
  final String? description;
  final RecurrenceFrequency frequency;
  final LocalDate startDate;
  final LocalDate? endDate;

  /// Próxima ocurrencia aún no registrada ni omitida.
  final LocalDate nextDate;
  final bool isAutomatic;
  final bool isPaused;

  /// Solo cuenta en los gastos: los ingresos y transferencias la ignoran.
  final RecurringPriority priority;

  /// Aporte fijo a ahorros (D101): una transferencia entre cuentas propias
  /// que nunca se registra sola; cada fecha espera confirmación.
  final bool isSavings;

  /// Tarjeta débito de la cuenta con la que se cobra (D104). Nula: se cobra
  /// a la cuenta. El gasto sale igual de la cuenta; la tarjeta solo dice
  /// con qué se pagó, como en un movimiento.
  final String? debitCardId;

  // Nombres para mostrar (resueltos por el repositorio).
  /// "Débito Bancolombia ••1234".
  final String? debitCardLabel;
  final String? accountName;
  final String? toAccountName;
  final String? categoryName;
  final String? categoryEmoji;

  /// Terminó: la próxima ocurrencia es posterior a la fecha final.
  bool get isFinished => endDate != null && nextDate.isAfter(endDate!);

  bool get isActive => !isPaused && !isFinished;

  /// Lo programado, en la moneda [code] si se cobra en ella.
  Money scheduledIn(String code) {
    final original = exchange?.original;
    return original?.currencyCode == code ? original! : amount;
  }

  /// Lo que se registra si esta vez cobraron [charged], que puede estar en
  /// la moneda de la cuenta o en la del cobro.
  ({Money amount, CurrencyExchange? exchange}) charge(Money charged) {
    final x = exchange;
    if (x == null || charged == amount) {
      return (amount: charged, exchange: x);
    }
    if (charged.currencyCode == x.original.currencyCode) {
      return (
        amount: x.rate.convert(charged),
        exchange: CurrencyExchange(original: charged, rate: x.rate),
      );
    }
    // Costó lo mismo en dólares, pero me cobraron otra cosa en pesos.
    return (
      amount: charged,
      exchange: charged.currencyCode == amount.currencyCode
          ? CurrencyExchange.fromTotals(charged, x.original)
          : null,
    );
  }

  String get title => description ?? categoryName ?? type.label;

  /// Borrador de la operación para una ocurrencia. [accountId] y
  /// [debitCardId], si esta vez se pagó con otra cuenta o tarjeta. Si no se
  /// dice la tarjeta, se usa la del recurrente, solo si se paga con su
  /// misma cuenta.
  TransactionDraft draftFor(
    LocalDate date, {
    Money? amount,
    CurrencyExchange? exchange,
    String? accountId,
    String? debitCardId,
  }) {
    final charged = amount != null && exchange != null
        ? (amount: amount, exchange: exchange)
        : charge(amount ?? this.amount);
    return RecurrenceRules.draft(
      type: type,
      date: date,
      amount: charged.amount,
      exchange: charged.exchange,
      accountId: accountId ?? this.accountId,
      debitCardId:
          debitCardId ??
          ((accountId ?? this.accountId) == this.accountId
              ? this.debitCardId
              : null),
      toAccountId: toAccountId,
      categoryId: categoryId,
      description: description,
    );
  }
}

final class RecurringInput {
  const RecurringInput({
    required this.type,
    required this.amount,
    required this.accountId,
    required this.frequency,
    required this.startDate,
    this.toAccountId,
    this.categoryId,
    this.description,
    this.endDate,
    this.isAutomatic = false,
    this.priority = RecurringPriority.essential,
    this.isSavings = false,
    this.exchange,
    this.debitCardId,
  });

  /// Un aporte fijo a ahorros (D101).
  const RecurringInput.savings({
    required Money amount,
    required String fromAccountId,
    required String toAccountId,
    required String name,
    required RecurrenceFrequency frequency,
    required LocalDate firstDate,
    CurrencyExchange? exchange,
  }) : this(
         type: TransactionType.transfer,
         amount: amount,
         exchange: exchange,
         accountId: fromAccountId,
         toAccountId: toAccountId,
         description: name,
         frequency: frequency,
         startDate: firstDate,
         isSavings: true,
       );

  final TransactionType type;
  final Money amount;
  final CurrencyExchange? exchange;
  final String accountId;
  final String? toAccountId;
  final String? categoryId;
  final String? description;
  final RecurrenceFrequency frequency;
  final LocalDate startDate;
  final LocalDate? endDate;
  final bool isAutomatic;
  final RecurringPriority priority;
  final bool isSavings;

  /// Tarjeta débito de [accountId] con la que se cobra (D104).
  final String? debitCardId;

  TransactionDraft get templateDraft => RecurrenceRules.draft(
    type: type,
    date: startDate,
    amount: amount,
    exchange: exchange,
    accountId: accountId,
    debitCardId: debitCardId,
    toAccountId: toAccountId,
    categoryId: categoryId,
    description: description,
  );
}

/// Qué se hizo con una fecha de un recurrente (D101).
enum OccurrenceStatus {
  confirmed('Confirmado'),
  skipped('Omitido');

  const OccurrenceStatus(this.label);

  final String label;
}

/// Una fecha ya decidida de un recurrente: se registró (con su movimiento)
/// o se omitió. Cada fecha se decide una sola vez.
final class RecurringOccurrence {
  const RecurringOccurrence({
    required this.ruleId,
    required this.date,
    required this.status,
    this.transactionId,
    this.amount,
  });

  final String ruleId;
  final LocalDate date;
  final OccurrenceStatus status;

  /// El movimiento registrado, si sigue existiendo.
  final String? transactionId;

  /// Lo que se registró, si el movimiento sigue existiendo.
  final Money? amount;
}

/// Ocurrencia vencida que espera confirmación.
final class PendingOccurrence {
  const PendingOccurrence({required this.rule, required this.date});

  final RecurringRule rule;
  final LocalDate date;
}

abstract final class RecurrenceRules {
  /// Límite de ocurrencias que se calculan de una vez (evita bucles largos si
  /// una fecha quedó muy atrás).
  static const maxOccurrences = 400;

  /// Frecuencias de un aporte a ahorros (D101).
  static const savingsFrequencies = [
    RecurrenceFrequency.weekly,
    RecurrenceFrequency.semimonthly,
    RecurrenceFrequency.monthly,
  ];

  static const allowedTypes = {
    TransactionType.income,
    TransactionType.expense,
    TransactionType.transfer,
  };

  static TransactionDraft draft({
    required TransactionType type,
    required LocalDate date,
    required Money amount,
    required String accountId,
    String? toAccountId,
    String? categoryId,
    String? description,
    String? debitCardId,
    CurrencyExchange? exchange,
  }) {
    Never missing(String what) => throw DomainException('Selecciona $what.');
    return switch (type) {
      TransactionType.income => IncomeDraft(
        date: date,
        amount: amount,
        exchange: exchange,
        accountId: accountId,
        categoryId: categoryId ?? missing('una categoría'),
        description: description,
      ),
      TransactionType.expense => ExpenseDraft(
        date: date,
        amount: amount,
        exchange: exchange,
        accountId: accountId,
        debitCardId: debitCardId,
        categoryId: categoryId ?? missing('una categoría'),
        description: description,
      ),
      TransactionType.transfer => TransferDraft(
        date: date,
        amount: amount,
        exchange: exchange,
        fromAccountId: accountId,
        toAccountId: toAccountId ?? missing('la cuenta de destino'),
        description: description,
      ),
      TransactionType.cardPayment ||
      TransactionType.cardFee ||
      TransactionType.refund ||
      TransactionType.adjustment ||
      TransactionType.loan ||
      TransactionType.sharedExpense ||
      TransactionType.bankLoan ||
      TransactionType.bankLoanPayment ||
      TransactionType.cashAdvance ||
      TransactionType.debtPayment => throw DomainException(
        '${type.label} no se puede programar como recurrente.',
      ),
    };
  }

  /// Valida lo que no depende de la base de datos. Cuentas y categorías las
  /// valida `LedgerRules` con el borrador de plantilla.
  static void validate(RecurringInput input) {
    if (!allowedTypes.contains(input.type)) {
      throw DomainException(
        '${input.type.label} no se puede programar como recurrente.',
      );
    }
    if (!input.amount.isPositive) {
      throw const DomainException('El importe debe ser mayor que cero.');
    }
    if (input.isSavings) {
      if (input.type != TransactionType.transfer) {
        throw const DomainException(
          'Un aporte a ahorros es una transferencia entre tus cuentas.',
        );
      }
      if (input.isAutomatic) {
        throw const DomainException(
          'Un aporte a ahorros nunca se registra solo: cada uno espera tu '
          'confirmación.',
        );
      }
      if ((input.description ?? '').trim().isEmpty) {
        throw const DomainException('Escribe un nombre para el aporte.');
      }
      if (!savingsFrequencies.contains(input.frequency)) {
        throw const DomainException(
          'Un aporte a ahorros es semanal, quincenal o mensual.',
        );
      }
    }
    final end = input.endDate;
    if (end != null && end.isBefore(input.startDate)) {
      throw const DomainException(
        'La fecha final no puede ser anterior a la de inicio.',
      );
    }
  }

  /// Ocurrencia siguiente a [date]. Las mensuales conservan el día de
  /// [anchor] (la fecha de inicio): el 31 cae el 30 en abril y vuelve al 31
  /// en mayo, sin "arrastrar" el ajuste.
  /// Las quincenales van del 15 al último día del mes y de ahí al 15 del
  /// siguiente.
  static LocalDate next(
    LocalDate date,
    RecurrenceFrequency frequency,
    LocalDate anchor,
  ) {
    if (frequency == RecurrenceFrequency.semimonthly) {
      final monthEnd = CardCycle.clampDay(date.year, date.month, 31);
      if (date.day < 15) return CardCycle.clampDay(date.year, date.month, 15);
      if (date.day < monthEnd.day) return monthEnd;
      return CardCycle.clampDay(date.year, date.month + 1, 15);
    }
    return frequency.months == 0
        ? date.addDays(frequency.days)
        : CardCycle.clampDay(
            date.year,
            date.month + frequency.months,
            anchor.day,
          );
  }

  /// Primera fecha del calendario de [frequency] desde [start] (incluido).
  /// Solo las quincenales pueden empezar después: el 15 o el último día.
  static LocalDate aligned(LocalDate start, RecurrenceFrequency frequency) {
    if (frequency != RecurrenceFrequency.semimonthly) return start;
    final monthEnd = CardCycle.clampDay(start.year, start.month, 31);
    return start.day == 15 || start == monthEnd
        ? start
        : next(start, frequency, start);
  }

  /// Ocurrencias desde la próxima pendiente hasta [until] (incluido),
  /// respetando la fecha final.
  static List<LocalDate> occurrencesUntil(RecurringRule rule, LocalDate until) {
    final result = <LocalDate>[];
    var date = rule.nextDate;
    while (!date.isAfter(until) &&
        (rule.endDate == null || !date.isAfter(rule.endDate!))) {
      if (result.length >= maxOccurrences) {
        throw const DomainException(
          'Hay demasiadas ocurrencias pendientes. Revisa la fecha de inicio.',
        );
      }
      result.add(date);
      date = next(date, rule.frequency, rule.startDate);
    }
    return result;
  }

  /// Primera ocurrencia del calendario de la regla que no sea anterior a
  /// [from]. Se usa al reactivar una regla pausada o al cambiar su
  /// frecuencia: no se crean pendientes del pasado.
  static LocalDate firstOnOrAfter(
    LocalDate start,
    RecurrenceFrequency frequency,
    LocalDate from,
  ) {
    var date = aligned(start, frequency);
    var guard = 0;
    while (date.isBefore(from)) {
      date = next(date, frequency, start);
      if (++guard > 10000) {
        throw const DomainException('La fecha de inicio es demasiado antigua.');
      }
    }
    return date;
  }

  /// La próxima ocurrencia de [rule], corregida si quedó más lejos de lo
  /// posible (D85). Solo se puede haber adelantado la primera desde hoy, y
  /// solo si ya se registró u omitió; todo lo demás es una fecha equivocada
  /// que saltaría cobros. [lastRecorded]: fecha del último movimiento que
  /// registró la regla.
  static LocalDate repairedNext(
    RecurringRule rule,
    LocalDate today, {
    LocalDate? lastRecorded,
  }) {
    // Con el reloj del teléfono atrasado, lo ya registrado sigue contando.
    final from = lastRecorded != null && lastRecorded.isAfter(today)
        ? lastRecorded
        : today;
    final first = firstOnOrAfter(rule.startDate, rule.frequency, from);
    if (!rule.nextDate.isAfter(first)) return rule.nextDate;
    final following = next(first, rule.frequency, rule.startDate);
    final isRecorded =
        lastRecorded != null &&
        first.daysUntil(lastRecorded).abs() <= rule.frequency.halfPeriodDays;
    if (rule.nextDate.isAfter(following)) return isRecorded ? following : first;
    // La de hoy se pudo omitir, y eso no deja movimiento.
    return isRecorded || first == from ? rule.nextDate : first;
  }

  /// Próxima ocurrencia de una regla al crearla ([current] nulo) o al
  /// guardar cambios en ella (D85):
  /// - una automática empieza hoy o después: no registra fechas pasadas;
  /// - si cambian el inicio o la frecuencia, es la primera del calendario
  ///   nuevo desde hoy, aunque la de antes fuera más lejana; en una que se
  ///   confirma a mano, lo que ya estaba vencido sigue pendiente;
  /// - lo que ya se registró u omitió no se repite.
  static LocalDate nextAfterSave({
    required RecurringRule? current,
    required LocalDate startDate,
    required RecurrenceFrequency frequency,
    required bool isAutomatic,
    required LocalDate today,
    LocalDate? lastRecorded,
  }) {
    if (current == null) {
      return isAutomatic
          ? firstOnOrAfter(startDate, frequency, today)
          : aligned(startDate, frequency);
    }
    final next = repairedNext(current, today, lastRecorded: lastRecorded);
    if (startDate == current.startDate && frequency == current.frequency) {
      final turnsOn = isAutomatic && !current.isAutomatic;
      return turnsOn && next.isBefore(today)
          ? firstOnOrAfter(startDate, frequency, today)
          : next;
    }
    final first = firstOnOrAfter(current.startDate, current.frequency, today);
    final LocalDate from;
    if (next.isAfter(first)) {
      from = first.addDays(1);
    } else {
      from = isAutomatic || next.isAfter(today) ? today : next;
    }
    return firstOnOrAfter(startDate, frequency, from);
  }

  /// Ocurrencias que esperan confirmación (reglas activas no automáticas),
  /// de la más antigua a la más reciente.
  static List<PendingOccurrence> pending(
    Iterable<RecurringRule> rules,
    LocalDate today,
  ) => [
    for (final r in rules)
      if (r.isActive && !r.isAutomatic)
        for (final d in occurrencesUntil(r, today))
          PendingOccurrence(rule: r, date: d),
  ]..sort((a, b) => a.date.compareTo(b.date));
}

abstract interface class RecurringRepository {
  Stream<List<RecurringRule>> watchRules();

  /// Con [today], una regla automática no registra fechas anteriores. Sin él
  /// empieza en su fecha de inicio.
  Future<String> create(RecurringInput input, {LocalDate? today});

  /// La próxima ocurrencia sale de [RecurrenceRules.nextAfterSave].
  Future<void> update(
    String id,
    RecurringInput input, {
    required LocalDate today,
  });

  /// Corrige las reglas con una próxima ocurrencia más lejana de lo posible
  /// ([RecurrenceRules.repairedNext]). Devuelve cuántas. Idempotente.
  Future<int> repairDates(LocalDate today);

  /// Al reactivar, la próxima ocurrencia pasa a ser la primera desde hoy.
  Future<void> setPaused(String id, {required bool paused, LocalDate? today});

  /// Los movimientos ya registrados se conservan.
  Future<void> delete(String id);

  /// Registra la ocurrencia [occurrence] (debe ser la próxima pendiente) con
  /// el importe y la fecha reales, y avanza la regla. Confirmar dos veces la
  /// misma ocurrencia falla en lugar de duplicar. [accountId] y [debitCardId],
  /// si esta vez se pagó con otra cuenta. [exchange], si esta vez la tasa de
  /// cambio fue otra.
  Future<String> confirm(
    String ruleId,
    LocalDate occurrence, {
    Money? amount,
    CurrencyExchange? exchange,
    LocalDate? date,
    String? accountId,
    String? debitCardId,
  });

  /// Omite la ocurrencia (no se pagó este mes, por ejemplo).
  Future<void> skip(String ruleId, LocalDate occurrence);

  /// Lo que se hizo con cada fecha de la regla (D101), de la más reciente a
  /// la más antigua. Las anteriores a v19 no tienen registro.
  Stream<List<RecurringOccurrence>> watchHistory(String ruleId);

  /// Termina un aporte a ahorros (D101): no genera más fechas y conserva su
  /// historial. Sin nada registrado ni omitido, se elimina.
  Future<void> finish(String id);

  /// Registra las ocurrencias vencidas de las reglas automáticas. Idempotente.
  Future<int> generateAutomatic(LocalDate today);
}

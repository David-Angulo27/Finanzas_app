import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../cards/card_cycle.dart';
import '../errors.dart';
import '../ledger/transaction.dart';

enum RecurrenceFrequency {
  weekly('Semanal', days: 7),
  biweekly('Cada 2 semanas', days: 14),
  monthly('Mensual', months: 1),
  bimonthly('Bimestral', months: 2),
  quarterly('Trimestral', months: 3),
  semiannual('Semestral', months: 6),
  yearly('Anual', months: 12);

  const RecurrenceFrequency(this.label, {this.days = 0, this.months = 0});

  final String label;
  final int days;
  final int months;

  /// Veces que ocurre en un año (52 semanas, 26 quincenas o 12 / meses).
  /// Sirve para expresar un compromiso como su equivalente mensual.
  int get perYear => months == 0 ? 364 ~/ days : 12 ~/ months;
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
    this.exchange,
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

  // Nombres para mostrar (resueltos por el repositorio).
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
  /// [debitCardId], si esta vez se pagó con otra cuenta.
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
      debitCardId: debitCardId,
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
    this.exchange,
  });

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

  TransactionDraft get templateDraft => RecurrenceRules.draft(
    type: type,
    date: startDate,
    amount: amount,
    exchange: exchange,
    accountId: accountId,
    toAccountId: toAccountId,
    categoryId: categoryId,
    description: description,
  );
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
  static LocalDate next(
    LocalDate date,
    RecurrenceFrequency frequency,
    LocalDate anchor,
  ) => frequency.months == 0
      ? date.addDays(frequency.days)
      : CardCycle.clampDay(
          date.year,
          date.month + frequency.months,
          anchor.day,
        );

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
    var date = start;
    var guard = 0;
    while (date.isBefore(from)) {
      date = next(date, frequency, start);
      if (++guard > 10000) {
        throw const DomainException('La fecha de inicio es demasiado antigua.');
      }
    }
    return date;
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

  Future<String> create(RecurringInput input);

  /// Si cambian la frecuencia o la fecha de inicio, la próxima ocurrencia se
  /// recalcula sin crear pendientes anteriores a la que ya estaba.
  Future<void> update(String id, RecurringInput input);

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

  /// Registra las ocurrencias vencidas de las reglas automáticas. Idempotente.
  Future<int> generateAutomatic(LocalDate today);
}

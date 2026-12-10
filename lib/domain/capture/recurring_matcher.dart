import 'dart:math';

import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../accounts/account.dart';
import '../ledger/transaction.dart';
import '../recurring/recurring.dart';
import 'capture.dart';
import 'merchant_names.dart';

/// Cuánto puede variar un cobro respecto a lo programado.
final class RecurringTolerance {
  const RecurringTolerance({this.percent = 5, this.days = 5});

  final int percent;
  final int days;
}

/// Un movimiento detectado que parece ser un pago recurrente. Es solo una
/// sugerencia: el usuario decide.
final class RecurringMatch {
  const RecurringMatch({
    required this.rule,
    required this.date,
    required this.score,
    required this.sameName,
    this.earlierPending = 0,
    this.recorded,
  });

  final RecurringRule rule;

  /// Para cuándo estaba programado.
  final LocalDate date;

  /// Qué tanto se parecen, de 0 a 100.
  final int score;

  /// El comercio se llama como el recurrente, o como uno de sus alias.
  final bool sameName;

  /// Pagos anteriores del mismo recurrente que siguen por confirmar.
  final int earlierPending;

  /// El pago de ese periodo que ya se registró, si lo hay.
  final TransactionView? recorded;

  bool get isPaid => recorded != null;

  /// Lo detectado menos lo programado; `null` si es igual o no se leyó.
  Money? differenceFrom(Money? detected) =>
      detected == null || detected == rule.scheduledIn(detected.currencyCode)
      ? null
      : detected - rule.scheduledIn(detected.currencyCode);
}

/// Compara los movimientos detectados con los pagos recurrentes.
abstract final class RecurringMatcher {
  /// Parecido mínimo para preguntar.
  static const minScore = 45;

  /// Desde aquí dos nombres se parecen, sin ser el mismo.
  static const closeName = 50;

  /// Recurrentes que podrían ser [t], del más parecido al menos parecido.
  ///
  /// El nombre es lo que más pesa. Sin él, el importe y la fecha tienen que
  /// coincidir casi exactamente: si no, cualquier compra parecería un
  /// recurrente.
  static List<RecurringMatch> find(
    DetectedTransaction t, {
    required Iterable<RecurringRule> rules,
    Map<String, Set<String>> aliases = const {},
    Iterable<TransactionView> transactions = const [],
    RecurringTolerance tolerance = const RecurringTolerance(),
    String? accountId,
  }) {
    final type = switch (t.type) {
      DetectedType.expense => TransactionType.expense,
      DetectedType.income => TransactionType.income,
      DetectedType.withdrawal || DetectedType.cardPayment => null,
    };
    if (type == null) return const [];
    final day = LocalDate.fromDateTime(t.occurredAt);
    final found = <RecurringMatch>[];
    for (final rule in rules) {
      if (rule.type != type ||
          rule.scheduledIn(t.currencyCode).currencyCode != t.currencyCode ||
          t.dismissedRuleIds.contains(rule.id)) {
        continue;
      }
      final search = _Search(
        t,
        rule,
        day,
        name: _name(t.merchantKey, rule, aliases[rule.id] ?? const {}),
        percent: tolerance.percent,
        window: min(tolerance.days, _halfPeriod(rule.frequency)),
        sameAccount: accountId != null && accountId == rule.accountId,
      );
      final match = search.due() ?? search.paid(transactions);
      if (match != null) found.add(match);
    }
    return found..sort((a, b) => b.score.compareTo(a.score));
  }

  /// La cuenta que dice el mensaje, si sirve para registrar el pago. Con
  /// `null` se usa la del recurrente.
  static Account? payingAccount(DetectedTransaction t, Account? detected) {
    if (detected == null || detected.currencyCode != t.currencyCode) {
      return null;
    }
    return t.type == DetectedType.income &&
            detected.group != AccountGroup.available
        ? null
        : detected;
  }

  static int _name(String? key, RecurringRule rule, Set<String> aliases) {
    if (key == null) return 0;
    return [
      MerchantNames.normalize(rule.title),
      ...aliases,
    ].map((name) => MerchantNames.similarity(key, name)).reduce(max);
  }

  /// Con más días, un cobro serviría para dos fechas del mismo recurrente.
  static int _halfPeriod(RecurrenceFrequency f) =>
      (f.months == 0 ? f.days : f.months * 30) ~/ 2;
}

/// Compara un movimiento con un solo recurrente.
final class _Search {
  const _Search(
    this.t,
    this.rule,
    this.day, {
    required this.name,
    required this.percent,
    required this.window,
    required this.sameAccount,
  });

  final DetectedTransaction t;
  final RecurringRule rule;
  final LocalDate day;
  final int name;
  final int percent;
  final int window;
  final bool sameAccount;

  bool get _sameName => name >= MerchantNames.same;

  /// Un pago que todavía no se ha registrado.
  RecurringMatch? due() {
    if (!rule.isActive) return null;
    final first = day.addDays(-window);
    var date = rule.nextDate;
    var earlier = 0;
    while (date.isBefore(first)) {
      if (++earlier > RecurrenceRules.maxOccurrences) return null;
      date = RecurrenceRules.next(date, rule.frequency, rule.startDate);
    }
    final end = rule.endDate;
    if (date.isAfter(day.addDays(window)) ||
        (end != null && date.isAfter(end))) {
      return null;
    }
    final score = _score(rule.scheduledIn(t.currencyCode), date, strict: false);
    return score == null
        ? null
        : RecurringMatch(
            rule: rule,
            date: date,
            score: score,
            sameName: _sameName,
            earlierPending: earlier,
          );
  }

  /// Un pago de este recurrente que ya se registró.
  RecurringMatch? paid(Iterable<TransactionView> transactions) {
    RecurringMatch? best;
    for (final r in transactions) {
      if (r.recurringRuleId != rule.id ||
          r.type != rule.type ||
          _distance(r.date) > window) {
        continue;
      }
      final paid = r.amountIn(t.currencyCode);
      if (paid == null) continue;
      final score = _score(paid, r.date, strict: true);
      if (score == null || score <= (best?.score ?? 0)) continue;
      best = RecurringMatch(
        rule: rule,
        date: r.date,
        score: score,
        sameName: _sameName,
        recorded: r,
      );
    }
    return best;
  }

  int _distance(LocalDate date) => DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays.abs();

  /// Nombre hasta 50, importe hasta 30, fecha hasta 20 y cuenta 5. `null` si
  /// no alcanza. Con [strict], el importe no puede salirse de la tolerancia.
  int? _score(Money expected, LocalDate date, {required bool strict}) {
    final amount = _amountPoints(expected, strict: strict);
    if (amount == null) return null;
    final names = switch (name) {
      >= MerchantNames.same => 50,
      _ when t.merchantKey == null => 15,
      >= RecurringMatcher.closeName => 25,
      _ => 0,
    };
    final days = window == 0 ? 20 : 20 - 15 * _distance(date) ~/ window;
    final points = names + amount + days + (sameAccount ? 5 : 0);
    return points < RecurringMatcher.minScore ? null : min(points, 100);
  }

  int? _amountPoints(Money expected, {required bool strict}) {
    final detected = t.amount;
    if (detected == null) return _sameName && !strict ? 0 : null;
    final difference = (detected.minor - expected.minor).abs();
    if (difference == 0) return 30;
    if (difference * 100 <= expected.minor * percent) return 20;
    // Con el mismo nombre el valor puede cambiar (un servicio público), pero
    // no tanto: un pedido en Rappi no es la suscripción a Rappi.
    final plausible =
        detected.minor <= expected.minor * 2 &&
        detected.minor * 2 >= expected.minor;
    return _sameName && plausible && !strict ? 0 : null;
  }
}

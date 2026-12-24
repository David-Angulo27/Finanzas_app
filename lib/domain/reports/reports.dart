import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../core/year_month.dart';
import '../accounts/account.dart';
import '../cards/card.dart';
import '../ledger/gmf.dart';
import '../ledger/transaction.dart';

/// Períodos de los informes (punto 27). Siempre son meses completos que
/// terminan en el mes actual.
enum ReportRange {
  thisMonth('Este mes', 1),
  last3('3 meses', 3),
  last6('6 meses', 6),
  last12('12 meses', 12),
  thisYear('Este año', 0);

  const ReportRange(this.label, this.months);

  final String label;

  /// Meses del período (0 = desde enero del año actual).
  final int months;

  ReportPeriod periodAt(LocalDate today) {
    final to = YearMonth.of(today);
    final from = months == 0
        ? YearMonth(today.year, 1)
        : YearMonth(to.year, to.month - months + 1);
    return ReportPeriod(from, to);
  }
}

/// Meses de [from] a [to], incluidos.
final class ReportPeriod {
  ReportPeriod(this.from, this.to) {
    if (to.compareTo(from) < 0) {
      throw ArgumentError('El período termina antes de empezar.');
    }
  }

  final YearMonth from;
  final YearMonth to;

  List<YearMonth> get months => [
    for (var m = from; m.compareTo(to) <= 0; m = m.next) m,
  ];

  bool contains(LocalDate date) {
    final m = YearMonth.of(date);
    return m.compareTo(from) >= 0 && m.compareTo(to) <= 0;
  }

  /// El mismo número de meses, hasta [to], pero al menos [minMonths]: las
  /// evoluciones necesitan varios puntos aunque el período sea un mes.
  ReportPeriod atLeast(int minMonths) => months.length >= minMonths
      ? this
      : ReportPeriod(YearMonth(to.year, to.month - minMonths + 1), to);

  @override
  bool operator ==(Object other) =>
      other is ReportPeriod && other.from == from && other.to == to;

  @override
  int get hashCode => Object.hash(from, to);
}

/// Ingresos y gastos de un mes.
final class MonthFlow {
  const MonthFlow({
    required this.month,
    required this.income,
    required this.expense,
  });

  final YearMonth month;

  /// Positivo.
  final Money income;

  /// Positivo (las devoluciones ya restadas).
  final Money expense;

  Money get net => income - expense;
}

/// Una fila de un desglose (categoría, cuenta o tarjeta).
final class ReportSlice {
  const ReportSlice({
    required this.key,
    required this.label,
    required this.amount,
    required this.percent,
    this.emoji,
  });

  /// Id de la categoría o cuenta; para mostrar se usa [label].
  final String key;
  final String label;
  final String? emoji;

  /// Positivo.
  final Money amount;

  /// Parte del total, de 0 a 100 (redondeado).
  final int percent;
}

/// Cambio de una categoría entre dos meses.
final class CategoryChange {
  const CategoryChange({
    required this.key,
    required this.label,
    required this.current,
    required this.previous,
    this.emoji,
  });

  final String key;
  final String label;
  final String? emoji;
  final Money current;
  final Money previous;

  Money get difference => current - previous;

  /// Variación porcentual; `null` si el mes anterior fue cero.
  int? get percentChange => previous.isZero
      ? null
      : (difference.minor * 100 / previous.minor).round();
}

/// Comparación de un mes con el anterior.
final class MonthComparison {
  const MonthComparison({
    required this.current,
    required this.previous,
    required this.changes,
  });

  final MonthFlow current;
  final MonthFlow previous;

  /// Gasto por categoría, de mayor a menor cambio (en valor absoluto).
  final List<CategoryChange> changes;
}

/// Saldo (o deuda) al cierre de un mes.
final class MonthPoint {
  const MonthPoint(this.month, this.value);

  final YearMonth month;
  final Money value;
}

/// Grupo de saldos para la evolución.
enum BalanceSeries {
  /// Dinero disponible (efectivo, bancos, billeteras).
  available,

  /// Lo que debo (tarjetas, préstamos y deudas con personas), en positivo.
  debt,
}

/// Cálculos de los informes. Siguen las mismas reglas que el resto de la
/// app: una devolución resta del gasto (D38), en un gasto compartido solo
/// cuenta mi parte (D40), y las transferencias, pagos de tarjeta,
/// préstamos, pagos de deuda y ajustes no son ingreso ni gasto.
///
/// El cuatro por mil (D106) es gasto: en un gasto va con él, y en un ingreso
/// o una transferencia es lo único que cuenta como gasto. Por categoría se
/// muestra aparte, en "4×1.000", y el ingreso cuenta por su valor original.
abstract final class ReportRules {
  /// Gasto que aporta una operación (positivo; negativo en una devolución),
  /// o `null` si no es un gasto. Incluye el cuatro por mil.
  static Money? spendingOf(TransactionView t) => switch (t.type) {
    TransactionType.expense ||
    TransactionType.cardFee ||
    TransactionType.sharedExpense ||
    // De una cuota, solo los intereses y el seguro.
    TransactionType.bankLoanPayment ||
    TransactionType.refund => -t.effect,
    _ => t.gmf,
  };

  /// Ingreso que aporta una operación, o `null` si no es un ingreso: su
  /// valor original (el cuatro por mil se cuenta como gasto).
  static Money? incomeOf(TransactionView t) =>
      t.type == TransactionType.income ? t.amount : null;

  /// Clave y nombre de la porción del cuatro por mil en [byCategory].
  static const gmfKey = '__4x1000__';
  static const gmfEmoji = '🏦';

  /// El cuatro por mil pagado en el período, en [currencyCode].
  static Money gmfPaid(
    Iterable<TransactionView> txs, {
    required ReportPeriod period,
    required String currencyCode,
  }) => _in(txs, period, currencyCode).fold(
    Money.zero(currencyCode),
    (sum, t) => t.gmf == null ? sum : sum + t.gmf!,
  );

  static Iterable<TransactionView> _in(
    Iterable<TransactionView> txs,
    ReportPeriod period,
    String currencyCode,
  ) => txs.where(
    (t) => t.currencyCode == currencyCode && period.contains(t.date),
  );

  /// Ingresos y gastos de cada mes del período (también los meses vacíos).
  static List<MonthFlow> monthlyFlows(
    Iterable<TransactionView> txs, {
    required ReportPeriod period,
    required String currencyCode,
  }) {
    final zero = Money.zero(currencyCode);
    final income = {for (final m in period.months) m: zero};
    final expense = {for (final m in period.months) m: zero};
    for (final t in _in(txs, period, currencyCode)) {
      final m = YearMonth.of(t.date);
      if (incomeOf(t) case final i?) income[m] = income[m]! + i;
      if (spendingOf(t) case final s?) expense[m] = expense[m]! + s;
    }
    return [
      for (final m in period.months)
        MonthFlow(month: m, income: income[m]!, expense: expense[m]!),
    ];
  }

  /// Suma de los flujos.
  static MonthFlow total(List<MonthFlow> flows, String currencyCode) =>
      flows.fold(
        MonthFlow(
          month: flows.isEmpty ? YearMonth(2000, 1) : flows.last.month,
          income: Money.zero(currencyCode),
          expense: Money.zero(currencyCode),
        ),
        (sum, f) => MonthFlow(
          month: sum.month,
          income: sum.income + f.income,
          expense: sum.expense + f.expense,
        ),
      );

  /// Gastos (o ingresos, con [income]) por categoría, de mayor a menor. Una
  /// categoría cuyas devoluciones igualan o superan el gasto no aparece.
  static List<ReportSlice> byCategory(
    Iterable<TransactionView> txs, {
    required ReportPeriod period,
    required String currencyCode,
    bool income = false,
  }) {
    final sums = <String, Money>{};
    final labels = <String, (String, String?)>{};
    for (final t in _in(txs, period, currencyCode)) {
      var value = income ? incomeOf(t) : spendingOf(t);
      if (value == null) continue;
      if (t.gmf case final gmf? when !income) {
        sums[gmfKey] = (sums[gmfKey] ?? Money.zero(currencyCode)) + gmf;
        labels[gmfKey] ??= (Gmf.label, gmfEmoji);
        value -= gmf;
        if (value.isZero) continue;
      }
      final key = t.categoryId ?? '';
      sums[key] = (sums[key] ?? Money.zero(currencyCode)) + value;
      labels[key] ??= (t.categoryName ?? 'Sin categoría', t.categoryEmoji);
    }
    return _slices(sums, (k) => labels[k]!, currencyCode);
  }

  /// Las [keep] porciones mayores y el resto sumado en una sola, "Otros"
  /// (para la dona del inicio). Si solo sobra una porción, se muestra tal
  /// cual: agruparla no ahorra nada. Los montos se suman en enteros y el
  /// porcentaje de "Otros" sale de su monto, no de sumar porcentajes ya
  /// redondeados.
  static List<ReportSlice> topWithOthers(
    List<ReportSlice> slices, {
    int keep = 3,
  }) {
    if (slices.length <= keep + 1) return slices;
    final rest = slices.skip(keep);
    final currency = slices.first.amount.currencyCode;
    final total = slices.fold(Money.zero(currency), (s, e) => s + e.amount);
    final others = rest.fold(Money.zero(currency), (s, e) => s + e.amount);
    return [
      ...slices.take(keep),
      ReportSlice(
        key: othersKey,
        label: 'Otros',
        amount: others,
        percent: (others.minor * 100 / total.minor).round(),
      ),
    ];
  }

  /// Clave de la porción "Otros" de [topWithOthers].
  static const othersKey = '__otros__';

  /// Gastos por cuenta que pagó: bancos, efectivo, billeteras (una compra
  /// con tarjeta débito cuenta en su banco). Lo que pagaron otras personas
  /// en un gasto compartido va en "Pagado por otras personas". Las tarjetas
  /// de crédito van en [byCard].
  static List<ReportSlice> byAccount(
    Iterable<TransactionView> txs, {
    required ReportPeriod period,
    required String currencyCode,
  }) {
    final sums = <String, Money>{};
    final labels = <String, String>{};
    for (final t in _in(txs, period, currencyCode)) {
      final value = spendingOf(t);
      if (value == null) continue;
      final payer = _payer(t);
      if (payer.isCreditCard) continue;
      final key = payer.isPersonDebt ? _others : payer.accountId;
      sums[key] = (sums[key] ?? Money.zero(currencyCode)) + value;
      labels[key] ??= payer.isPersonDebt
          ? 'Pagado por otras personas'
          : payer.accountName;
    }
    return _slices(sums, (k) => (labels[k]!, null), currencyCode);
  }

  /// Gastos por tarjeta: de crédito (por tarjeta) y débito (por tarjeta
  /// débito usada; el gasto sale de su banco).
  static List<ReportSlice> byCard(
    Iterable<TransactionView> txs, {
    required ReportPeriod period,
    required String currencyCode,
  }) {
    final sums = <String, Money>{};
    final labels = <String, String>{};
    for (final t in _in(txs, period, currencyCode)) {
      final value = spendingOf(t);
      if (value == null) continue;
      final payer = _payer(t);
      final String key;
      final String label;
      if (payer.isCreditCard) {
        key = payer.accountId;
        label = payer.accountName;
      } else if (t.debitCardId case final id?) {
        key = 'debit:$id';
        label = t.debitCardLabel ?? 'Tarjeta débito';
      } else {
        continue;
      }
      sums[key] = (sums[key] ?? Money.zero(currencyCode)) + value;
      labels[key] ??= label;
    }
    return _slices(sums, (k) => (labels[k]!, null), currencyCode);
  }

  static const _others = '_others';

  /// Quién puso el dinero de un gasto: la cuenta que paga, la que recibe la
  /// devolución, o la deuda con quien pagó un gasto compartido.
  static TransactionLine _payer(TransactionView t) => switch (t.type) {
    TransactionType.sharedExpense =>
      t.lines.where((l) => !l.isPersonDebt).firstOrNull ?? t.lines.first,
    _ => t.mainLine,
  };

  static List<ReportSlice> _slices(
    Map<String, Money> sums,
    (String, String?) Function(String key) label,
    String currencyCode,
  ) {
    final positive = sums.entries.where((e) => e.value.isPositive).toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final total = positive.fold(
      Money.zero(currencyCode),
      (s, e) => s + e.value,
    );
    return [
      for (final e in positive)
        ReportSlice(
          key: e.key,
          label: label(e.key).$1,
          emoji: label(e.key).$2,
          amount: e.value,
          percent: total.isZero
              ? 0
              : (e.value.minor * 100 / total.minor).round(),
        ),
    ];
  }

  /// Compara [month] con el mes anterior: totales y gasto por categoría.
  static MonthComparison compareMonths(
    Iterable<TransactionView> txs, {
    required YearMonth month,
    required String currencyCode,
  }) {
    final both = ReportPeriod(month.previous, month);
    final flows = monthlyFlows(txs, period: both, currencyCode: currencyCode);
    List<ReportSlice> of(YearMonth m) =>
        byCategory(txs, period: ReportPeriod(m, m), currencyCode: currencyCode);
    final now = {for (final s in of(month)) s.key: s};
    final before = {for (final s in of(month.previous)) s.key: s};
    final zero = Money.zero(currencyCode);
    final changes = [
      for (final key in {...now.keys, ...before.keys})
        CategoryChange(
          key: key,
          label: (now[key] ?? before[key])!.label,
          emoji: (now[key] ?? before[key])!.emoji,
          current: now[key]?.amount ?? zero,
          previous: before[key]?.amount ?? zero,
        ),
    ]..sort((a, b) => b.difference.abs().compareTo(a.difference.abs()));
    return MonthComparison(
      current: flows.last,
      previous: flows.first,
      changes: changes,
    );
  }

  /// Saldo disponible o deuda al cierre de cada mes, derivado como siempre:
  /// saldo inicial (si la cuenta ya existía) + partidas hasta ese día. El
  /// mes actual se corta en [today]. Los meses en que aún no existía ninguna
  /// cuenta del grupo no aparecen (no es lo mismo que tener cero).
  static List<MonthPoint> balanceEvolution(
    Iterable<Account> accounts,
    Iterable<TransactionView> txs, {
    required ReportPeriod period,
    required String currencyCode,
    required BalanceSeries series,
    required LocalDate today,
  }) {
    bool inSeries(Account a) =>
        a.currencyCode == currencyCode &&
        switch (series) {
          BalanceSeries.available => a.group == AccountGroup.available,
          BalanceSeries.debt => a.group == AccountGroup.debt,
        };
    final included = {
      for (final a in accounts)
        if (inSeries(a)) a.id: a,
    };
    // Una sola pasada: partidas ordenadas por fecha y un acumulado que avanza
    // mes a mes (con años de movimientos, sumar todo para cada mes era lento).
    int key(LocalDate d) => d.year * 10000 + d.month * 100 + d.day;
    final lines = [
      for (final t in txs)
        for (final l in t.lines)
          if (included.containsKey(l.accountId)) (key(t.date), l.amount),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    LocalDate endOf(YearMonth m) => m.last.isAfter(today) ? today : m.last;
    var movements = Money.zero(currencyCode);
    var next = 0;
    final points = <MonthPoint>[];
    for (final m in period.months) {
      final end = endOf(m);
      while (next < lines.length && lines[next].$1 <= key(end)) {
        movements += lines[next].$2;
        next++;
      }
      if (!included.values.any((a) => !a.openingDate.isAfter(end))) continue;
      var sum = movements;
      for (final a in included.values) {
        if (!a.openingDate.isAfter(end)) sum += a.openingBalance;
      }
      // La deuda se muestra en positivo.
      points.add(MonthPoint(m, series == BalanceSeries.debt ? -sum : sum));
    }
    return points;
  }

  /// Lo que se pagó de préstamos en el período: lo que bajó la deuda y lo
  /// que fue gasto (intereses y seguro).
  static ({Money capital, Money cost}) loanPayments(
    Iterable<TransactionView> txs, {
    required ReportPeriod period,
    required String currencyCode,
  }) {
    var capital = Money.zero(currencyCode);
    var cost = Money.zero(currencyCode);
    for (final t in _in(txs, period, currencyCode)) {
      final split = t.loanSplit;
      if (split == null) continue;
      final paid = split.interest + split.insurance;
      cost = cost + paid;
      capital = capital + (t.amount - paid);
    }
    return (capital: capital, cost: cost);
  }

  /// Los avances de tarjeta (D100), como financiación y no como ingreso: lo
  /// recibido y las comisiones del período, y lo que falta hoy de los
  /// avances en [currencyCode] (capital, intereses estimados y cuotas).
  static AdvanceTotals advances(
    Iterable<TransactionView> txs,
    Iterable<InstallmentPlanView> plans, {
    required ReportPeriod period,
    required String currencyCode,
  }) {
    final zero = Money.zero(currencyCode);
    var received = zero;
    var fees = zero;
    for (final t in _in(txs, period, currencyCode)) {
      if (t.type == TransactionType.cashAdvance) received = received + t.amount;
      if (t.feeOfId != null) fees = fees + t.amount;
    }
    var pending = zero;
    var interestLeft = zero;
    var paid = 0;
    var left = 0;
    final byCard = <String, Money>{};
    for (final p in plans) {
      if (!p.isAdvance || p.total.currencyCode != currencyCode) continue;
      pending = pending + p.pendingPrincipal;
      interestLeft = interestLeft + p.pendingInterest;
      paid += p.paidCount;
      left += p.count - p.paidCount;
      if (p.pendingPrincipal.isPositive) {
        byCard.update(
          p.cardName,
          (s) => s + p.pendingPrincipal,
          ifAbsent: () => p.pendingPrincipal,
        );
      }
    }
    return AdvanceTotals(
      received: received,
      fees: fees,
      pending: pending,
      interestLeft: interestLeft,
      paidInstallments: paid,
      pendingInstallments: left,
      pendingByCard: byCard,
    );
  }

  /// Lo destinado al ahorro en el período (D101): solo los aportes
  /// confirmados, en la moneda de la cuenta de origen. Es una transferencia
  /// entre cuentas propias: no cuenta como gasto.
  static SavingsTotals savings(
    Iterable<TransactionView> txs, {
    required ReportPeriod period,
    required String currencyCode,
  }) {
    var total = Money.zero(currencyCode);
    var count = 0;
    final byAccount = <String, Money>{};
    for (final t in _in(txs, period, currencyCode)) {
      if (!t.isSavings || t.type != TransactionType.transfer) continue;
      total = total + t.amount;
      count++;
      final to = t.destination?.accountName ?? '';
      byAccount.update(to, (s) => s + t.amount, ifAbsent: () => t.amount);
    }
    return SavingsTotals(total: total, count: count, byAccount: byAccount);
  }

  /// Cuotas pendientes de las tarjetas por mes de vencimiento, desde el mes
  /// de [today] (las vencidas cuentan en ese mes) y hasta [months] meses.
  static List<MonthPoint> pendingInstallments(
    Iterable<CardSummary> cards, {
    required String currencyCode,
    required LocalDate today,
    int months = 12,
  }) {
    final first = YearMonth.of(today);
    final period = ReportPeriod(
      first,
      YearMonth(first.year, first.month + months - 1),
    );
    final sums = {for (final m in period.months) m: Money.zero(currencyCode)};
    for (final c in cards) {
      if (c.account.currencyCode != currencyCode) continue;
      for (final i in c.pendingInstallments) {
        var m = YearMonth.of(i.dueDate);
        if (m.compareTo(first) < 0) m = first;
        if (sums.containsKey(m)) sums[m] = sums[m]! + i.principal;
      }
    }
    return [for (final m in period.months) MonthPoint(m, sums[m]!)];
  }
}

/// Resumen de los avances de tarjeta (D100).
/// Lo destinado al ahorro en un período (D101).
final class SavingsTotals {
  const SavingsTotals({
    required this.total,
    required this.count,
    required this.byAccount,
  });

  final Money total;

  /// Aportes confirmados.
  final int count;

  /// Lo aportado a cada cuenta de destino.
  final Map<String, Money> byAccount;

  bool get isEmpty => count == 0;
}

final class AdvanceTotals {
  const AdvanceTotals({
    required this.received,
    required this.fees,
    required this.pending,
    required this.interestLeft,
    required this.paidInstallments,
    required this.pendingInstallments,
    required this.pendingByCard,
  });

  /// Dinero recibido en avances en el período (no es ingreso).
  final Money received;

  /// Comisiones de avances en el período (sí son gasto).
  final Money fees;

  /// Capital que falta pagar, hoy.
  final Money pending;

  /// Intereses estimados que faltan.
  final Money interestLeft;
  final int paidInstallments;
  final int pendingInstallments;

  /// Lo que falta por tarjeta.
  final Map<String, Money> pendingByCard;

  bool get isEmpty =>
      received.isZero &&
      fees.isZero &&
      pending.isZero &&
      paidInstallments == 0 &&
      pendingInstallments == 0;
}

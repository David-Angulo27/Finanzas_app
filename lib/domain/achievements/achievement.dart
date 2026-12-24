import '../../core/local_date.dart';
import '../../core/year_month.dart';
import '../budgets/budget.dart';
import '../cards/card.dart';
import '../debts/debt.dart';
import '../ledger/transaction.dart';
import '../loans/loan.dart';
import '../reports/reports.dart';

/// Los logros (D109). Son pocos a propósito: celebran hábitos que ayudan, sin
/// rachas diarias, sin contar movimientos y sin premiar el uso del crédito.
/// Nunca muestran importes. Se guardan por [name]: reordenar no cambia nada.
enum Achievement {
  firstStep('🌱', 'Primer paso', 'Registraste tu primer movimiento.'),
  dataSafe('🛡️', 'Datos a salvo', 'Hiciste tu primera copia de seguridad.'),
  fullMonth(
    '📅',
    'Mes completo',
    'Registraste algo en cada semana del mes.',
    repeats: true,
  ),
  allClear(
    '✅',
    'Todo al día',
    'Dejaste en cero los movimientos detectados y los pagos por confirmar.',
  ),
  withinBudget(
    '🎯',
    'Dentro del presupuesto',
    'Terminaste un mes sin pasarte de ningún presupuesto.',
    repeats: true,
  ),
  greenMonth(
    '💚',
    'Mes en verde',
    'Terminaste un mes con más ingresos que gastos.',
    repeats: true,
  ),
  firstSaving('🐷', 'Primer ahorro', 'Confirmaste tu primer aporte a ahorros.'),
  debtCleared(
    '🏁',
    'Deuda saldada',
    'Pagaste del todo una deuda, un préstamo o una compra a cuotas.',
    repeats: true,
  );

  const Achievement(
    this.emoji,
    this.title,
    this.description, {
    this.repeats = false,
  });

  final String emoji;
  final String title;
  final String description;

  /// Se puede ganar más de una vez (lleva ×2, ×3…).
  final bool repeats;

  static Achievement? byName(String name) {
    for (final a in values) {
      if (a.name == name) return a;
    }
    return null;
  }
}

/// Lo que hace falta para saber qué logros se ganaron. Todo sale de los datos
/// que la app ya tiene; no se guarda nada nuevo para calcularlos.
final class AchievementFacts {
  const AchievementFacts({
    required this.today,
    required this.mainCurrency,
    required this.transactions,
    required this.lastBackup,
    required this.budgets,
    required this.pendingDetected,
    required this.pendingRecurring,
    required this.handledDetected,
    required this.debts,
    required this.loans,
    required this.installmentPlans,
  });

  final LocalDate today;
  final String mainCurrency;
  final List<TransactionView> transactions;
  final DateTime? lastBackup;

  /// Un mes cuenta solo con los presupuestos que ya existían en él.
  final List<Budget> budgets;

  /// Movimientos detectados por revisar y pagos recurrentes por confirmar.
  final int pendingDetected;
  final int pendingRecurring;

  /// Ya confirmó al menos un movimiento detectado.
  final bool handledDetected;
  final List<Debt> debts;
  final List<Loan> loans;
  final List<InstallmentPlanView> installmentPlans;
}

/// Lo guardado de un logro: cuántas veces se ganó y cuántas ya se celebraron.
final class AchievementRecord {
  const AchievementRecord({
    required this.achievement,
    required this.count,
    required this.celebrated,
    this.earnedAt,
  });

  final Achievement achievement;

  /// Veces ganado (0 = aún no). Nunca baja: borrar un movimiento no quita un
  /// logro ya ganado.
  final int count;

  /// Veces ya celebradas en Inicio.
  final int celebrated;

  /// Cuándo se ganó la primera vez. `null` si ya lo tenía cuando llegaron los
  /// logros (se reconoció en silencio).
  final DateTime? earnedAt;

  bool get isEarned => count > 0;
  bool get awaitsCelebration => count > celebrated;
}

abstract final class AchievementRules {
  /// Cuántas veces se ganó cada logro con los datos de hoy.
  static Map<Achievement, int> counts(AchievementFacts f) => {
    Achievement.firstStep: f.transactions.any(_isOwnMovement) ? 1 : 0,
    Achievement.dataSafe: f.lastBackup == null ? 0 : 1,
    Achievement.fullMonth: _fullMonths(f),
    Achievement.allClear: _allClear(f) ? 1 : 0,
    Achievement.withinBudget: _monthsWithinBudget(f),
    Achievement.greenMonth: _greenMonths(f),
    Achievement.firstSaving:
        f.transactions.any(
          (t) => t.isSavings && t.type == TransactionType.transfer,
        )
        ? 1
        : 0,
    Achievement.debtCleared: _cleared(f),
  };

  /// Un ajuste corrige un saldo: no es un movimiento registrado.
  static bool _isOwnMovement(TransactionView t) =>
      t.type != TransactionType.adjustment;

  /// Las cuatro semanas del mes: 1–7, 8–14, 15–21 y del 22 al final.
  static int weekOf(LocalDate date) => date.day > 21 ? 3 : (date.day - 1) ~/ 7;

  static int _fullMonths(AchievementFacts f) {
    final weeks = <YearMonth, Set<int>>{};
    for (final t in f.transactions) {
      if (!_isOwnMovement(t) || t.date.isAfter(f.today)) continue;
      (weeks[YearMonth.of(t.date)] ??= {}).add(weekOf(t.date));
    }
    return weeks.values.where((w) => w.length == 4).length;
  }

  /// Sin nada pendiente, y después de haber revisado algo: con la app recién
  /// instalada no hay nada que celebrar.
  static bool _allClear(AchievementFacts f) =>
      f.pendingDetected == 0 &&
      f.pendingRecurring == 0 &&
      (f.handledDetected ||
          f.transactions.any((t) => t.recurringRuleId != null));

  /// Meses ya terminados, desde el primer movimiento.
  static List<YearMonth> _pastMonths(AchievementFacts f) {
    final current = YearMonth.of(f.today);
    YearMonth? first;
    for (final t in f.transactions) {
      final m = YearMonth.of(t.date);
      if (first == null || m.compareTo(first) < 0) first = m;
    }
    if (first == null) return const [];
    return [for (var m = first; m.compareTo(current) < 0; m = m.next) m];
  }

  static int _monthsWithinBudget(AchievementFacts f) {
    var months = 0;
    for (final m in _pastMonths(f)) {
      final active = [
        for (final b in f.budgets)
          if (b.since == null || !m.last.isBefore(b.since!)) b,
      ];
      if (active.isEmpty) continue;
      final kept = active.every(
        (b) =>
            BudgetRules.spent(
              f.transactions,
              categoryId: b.categoryId,
              currencyCode: b.limit.currencyCode,
              month: m,
            ) <=
            b.limit,
      );
      if (kept) months++;
    }
    return months;
  }

  static int _greenMonths(AchievementFacts f) {
    final months = _pastMonths(f);
    if (months.isEmpty) return 0;
    return ReportRules.monthlyFlows(
      f.transactions,
      period: ReportPeriod(months.first, months.last),
      currencyCode: f.mainCurrency,
    ).where((m) => m.income.isPositive && m.income > m.expense).length;
  }

  /// Deudas con personas, préstamos y compras a cuotas pagados del todo en la
  /// app (no los que ya estaban pagados al registrarlos).
  static int _cleared(AchievementFacts f) =>
      f.debts
          .where((d) => !d.isEmpty && d.isSettled && d.paid.isPositive)
          .length +
      f.loans.where((l) => l.isPaidOff && l.paidInApp > 0).length +
      f.installmentPlans
          .where((p) => p.isCompleted && p.installments.any((i) => i.isPaid))
          .length;

  /// Lo que hay que guardar: [computed] sobre lo [stored]. La primera vez
  /// (nada guardado), lo que ya tenía queda ganado sin celebración ni fecha.
  /// Después, cada logro solo sube; al subir lleva la fecha de [now].
  static List<AchievementRecord> update(
    List<AchievementRecord> stored,
    Map<Achievement, int> computed,
    DateTime now,
  ) {
    final byKey = {for (final r in stored) r.achievement: r};
    final first = stored.isEmpty;
    return [
      for (final a in Achievement.values)
        if (byKey[a] case final old?)
          if ((computed[a] ?? 0) > old.count)
            AchievementRecord(
              achievement: a,
              count: a.repeats ? computed[a]! : 1,
              celebrated: old.celebrated,
              earnedAt: old.earnedAt ?? (old.count == 0 ? now : null),
            )
          else
            old
        else
          AchievementRecord(
            achievement: a,
            count: _capped(a, computed[a] ?? 0),
            celebrated: first ? _capped(a, computed[a] ?? 0) : 0,
            earnedAt: first || (computed[a] ?? 0) == 0 ? null : now,
          ),
    ];
  }

  static int _capped(Achievement a, int count) =>
      a.repeats ? count : (count > 0 ? 1 : 0);

  /// Los que esperan su celebración, en el orden de la lista.
  static List<Achievement> toCelebrate(List<AchievementRecord> records) => [
    for (final r in records)
      if (r.awaitsCelebration) r.achievement,
  ];
}

/// Guarda los logros ganados. La implementación vive en la capa de datos.
abstract interface class AchievementRepository {
  Stream<List<AchievementRecord>> watchAll();

  /// Guarda lo ganado con los datos de hoy ([AchievementRules.update]).
  Future<void> record(Map<Achievement, int> computed, DateTime now);

  /// Ya se celebró todo lo ganado hasta ahora.
  Future<void> markCelebrated();
}

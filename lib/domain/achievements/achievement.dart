import '../../core/local_date.dart';
import '../../core/year_month.dart';
import '../budgets/budget.dart';
import '../cards/card.dart';
import '../debts/debt.dart';
import '../ledger/transaction.dart';
import '../loans/loan.dart';
import '../reports/reports.dart';

/// Los dos grupos de logros: hábitos que cuidan el dinero (D109) y funciones
/// de la app por descubrir (D111).
enum AchievementGroup {
  habits('Hábitos'),
  discover('Descubre Hoymoni');

  const AchievementGroup(this.title);

  final String title;
}

/// Los logros (D109, D111). Celebran hábitos que ayudan y dan a conocer lo que
/// hace la app, sin rachas diarias, sin contar movimientos y sin premiar el uso
/// del crédito. Nunca muestran importes. Se guardan por [name]: reordenar no
/// cambia nada.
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
  ),

  // Descubre Hoymoni (D111): se gana la primera vez que se usa la función.
  scanned(
    '📸',
    'Sin teclear',
    'Registraste una compra con el QR de una factura o la foto de un recibo.',
    group: AchievementGroup.discover,
  ),
  captured(
    '📩',
    'Te avisé',
    'Confirmaste un movimiento que llegó por SMS.',
    group: AchievementGroup.discover,
  ),
  autopilot(
    '🔁',
    'Piloto automático',
    'Creaste tu primer pago que se repite.',
    group: AchievementGroup.discover,
  ),
  withPlan(
    '📝',
    'Con un plan',
    'Creaste tu primer presupuesto.',
    group: AchievementGroup.discover,
  ),
  reconciled(
    '🏛️',
    'Cuentas claras',
    'Conciliaste una cuenta con el saldo de tu banco.',
    group: AchievementGroup.discover,
  ),
  withFriends(
    '🤝',
    'Entre amigos',
    'Registraste una deuda o un gasto compartido con una persona.',
    group: AchievementGroup.discover,
  ),
  withReceipt(
    '📎',
    'Con soporte',
    'Adjuntaste tu primer comprobante a un movimiento.',
    group: AchievementGroup.discover,
  ),
  locked(
    '🔒',
    'Bajo llave',
    'Activaste el PIN para abrir la app.',
    group: AchievementGroup.discover,
  ),
  oneTap(
    '📱',
    'A un toque',
    'Pusiste el widget o abriste la app con un acceso directo.',
    group: AchievementGroup.discover,
  ),
  inCalendar(
    '📆',
    'En tu calendario',
    'Agregaste un pago a tu calendario.',
    group: AchievementGroup.discover,
  ),
  sheetReady(
    '📈',
    'Hoja lista',
    'Exportaste tus movimientos a Google Sheets, Excel o CSV.',
    group: AchievementGroup.discover,
  ),
  shared(
    '📣',
    'Compartido',
    'Compartiste un resumen con alguien.',
    group: AchievementGroup.discover,
  );

  const Achievement(
    this.emoji,
    this.title,
    this.description, {
    this.repeats = false,
    this.group = AchievementGroup.habits,
  });

  final String emoji;
  final String title;
  final String description;

  /// Se puede ganar más de una vez (lleva ×2, ×3…).
  final bool repeats;

  final AchievementGroup group;

  /// Los de [group], en el orden de la lista.
  static List<Achievement> of(AchievementGroup group) => [
    for (final a in values)
      if (a.group == group) a,
  ];

  /// Los que solo se saben al hacerlo, porque no dejan nada guardado: se
  /// ganan con [AchievementRepository.unlock]. Sin teclear, Hoja lista y A un
  /// toque también se ganan así con un recibo, con Excel o CSV y con un acceso
  /// directo.
  static const byAction = {inCalendar, shared};

  static Achievement? byName(String name) {
    for (final a in values) {
      if (a.name == name) return a;
    }
    return null;
  }
}

/// Si hay algo guardado de las funciones que dan logros de Descubre Hoymoni
/// (D111). Solo si existe, nunca qué es.
final class AchievementTraces {
  const AchievementTraces({
    this.invoice = false,
    this.attachment = false,
    this.reconciliation = false,
    this.sharedExpense = false,
  });

  static const none = AchievementTraces();

  /// Un gasto con el QR de una factura electrónica (D102).
  final bool invoice;

  /// Un comprobante adjunto a un movimiento (D84).
  final bool attachment;
  final bool reconciliation;
  final bool sharedExpense;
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
    this.hasRecurringRule = false,
    this.pinEnabled = false,
    this.sheetsExported = false,
    this.traces = AchievementTraces.none,
    this.widgetPinned = false,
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

  /// Creó al menos un pago que se repite.
  final bool hasRecurringRule;
  final bool pinEnabled;

  /// Exportó a Google Sheets al menos una vez (D87).
  final bool sheetsExported;
  final AchievementTraces traces;

  /// Hay un widget de Hoymoni en la pantalla de inicio (D71, D82).
  final bool widgetPinned;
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
    Achievement.scanned: f.traces.invoice ? 1 : 0,
    Achievement.captured: f.handledDetected ? 1 : 0,
    Achievement.autopilot: f.hasRecurringRule ? 1 : 0,
    Achievement.withPlan: f.budgets.isNotEmpty ? 1 : 0,
    Achievement.reconciled: f.traces.reconciliation ? 1 : 0,
    Achievement.withFriends: f.debts.isNotEmpty || f.traces.sharedExpense
        ? 1
        : 0,
    Achievement.withReceipt: f.traces.attachment ? 1 : 0,
    Achievement.locked: f.pinEnabled ? 1 : 0,
    Achievement.sheetReady: f.sheetsExported ? 1 : 0,
    Achievement.oneTap: f.widgetPinned ? 1 : 0,
    for (final a in Achievement.byAction) a: 0,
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

  /// Lo que hay que guardar: [computed] sobre lo [stored]. Un logro que aún
  /// no estaba guardado (la primera vez, o uno que llegó con una versión
  /// nueva, D111) queda con lo que ya tenía, sin celebración ni fecha: así no
  /// salta una lluvia de celebraciones. Después, cada logro solo sube; al
  /// subir lleva la fecha de [now].
  static List<AchievementRecord> update(
    List<AchievementRecord> stored,
    Map<Achievement, int> computed,
    DateTime now,
  ) {
    final byKey = {for (final r in stored) r.achievement: r};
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
            celebrated: _capped(a, computed[a] ?? 0),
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

  /// Gana [achievement] al hacer la acción (D111), si aún no lo tenía: queda
  /// esperando su celebración, con la fecha de [now].
  Future<void> unlock(Achievement achievement, DateTime now);

  /// Lo guardado de las funciones de Descubre Hoymoni, al día.
  Stream<AchievementTraces> watchTraces();

  /// Ya se celebró todo lo ganado hasta ahora.
  Future<void> markCelebrated();
}

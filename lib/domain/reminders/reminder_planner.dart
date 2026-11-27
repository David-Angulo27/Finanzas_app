import '../../core/local_date.dart';
import '../../core/money/money_formatter.dart';
import '../budgets/budget.dart';
import '../cards/card.dart';
import '../recurring/recurring.dart';

/// Notificación local programada para una fecha y hora.
final class Reminder {
  const Reminder({
    required this.id,
    required this.at,
    required this.title,
    required this.body,
  });

  final int id;
  final DateTime at;
  final String title;
  final String body;

  @override
  String toString() => '$at · $title · $body';
}

/// Aviso inmediato que se envía una sola vez (se registra su [key]).
final class OneTimeAlert {
  const OneTimeAlert({
    required this.key,
    required this.title,
    required this.body,
  });

  final String key;
  final String title;
  final String body;
}

/// Decide QUÉ recordar y CUÁNDO. No sabe nada de Android: la capa de datos
/// solo programa lo que este planificador devuelve.
abstract final class ReminderPlanner {
  /// Hora local de los recordatorios.
  static const hour = 9;

  /// Cuántos días hacia adelante se programan (se reprograma cada vez que se
  /// abre la app).
  static const horizonDays = 35;

  /// Días de anticipación para el pago de tarjeta.
  static const cardNoticeDays = 3;

  static DateTime _at(LocalDate d) => DateTime(d.year, d.month, d.day, hour);

  static List<Reminder> plan({
    required DateTime now,
    required Iterable<RecurringRule> rules,
    required Iterable<CardSummary> cards,
  }) {
    final today = LocalDate.fromDateTime(now);
    final horizon = today.addDays(horizonDays);
    final drafts = <({DateTime at, String title, String body})>[];

    void add(LocalDate day, String title, String body) {
      final at = _at(day);
      if (at.isAfter(now)) drafts.add((at: at, title: title, body: body));
    }

    // Recurrentes por confirmar que ya vencieron: un solo aviso.
    final overdue = RecurrenceRules.pending(rules, today.addDays(-1)).length;
    if (overdue > 0) {
      final next = _at(today).isAfter(now) ? today : today.addDays(1);
      add(
        next,
        overdue == 1
            ? 'Tienes 1 movimiento recurrente por confirmar'
            : 'Tienes $overdue movimientos recurrentes por confirmar',
        'Ábrelo para registrarlo con el importe real u omitirlo.',
      );
    }

    // Próximas ocurrencias (las automáticas se registran solas: no se avisan).
    for (final r in rules) {
      if (!r.isActive || r.isAutomatic) continue;
      for (final d in RecurrenceRules.occurrencesUntil(r, horizon)) {
        if (d.isBefore(today)) continue;
        add(
          d,
          '${r.type.label} pendiente: ${r.title}',
          '${MoneyFormatter.format(r.amount)} · Toca para confirmarlo.',
        );
      }
    }

    // Pago de tarjeta: unos días antes y el mismo día.
    for (final c in cards) {
      if (c.account.isArchived) continue;
      final amount = c.suggestedPayment(today);
      if (!amount.isPositive) continue;
      final due = c.nextDue(today);
      final value = MoneyFormatter.format(amount);
      add(
        due.addDays(-cardNoticeDays),
        'Tu tarjeta ${c.account.name} vence en $cardNoticeDays días',
        'Pago sugerido: $value.',
      );
      add(
        due,
        'Hoy vence el pago de ${c.account.name}',
        'Pago sugerido: $value.',
      );
    }

    drafts.sort((a, b) => a.at.compareTo(b.at));
    return [
      for (final (i, d) in drafts.indexed)
        Reminder(id: i + 1, at: d.at, title: d.title, body: d.body),
    ];
  }

  /// Avisos de presupuesto del mes que aún no se enviaron. Si ya se excedió,
  /// solo se avisa eso (no además "llegaste al 80 %").
  static List<OneTimeAlert> budgetAlerts(
    Iterable<BudgetStatus> statuses,
    Set<String> alreadySent,
  ) {
    final alerts = <OneTimeAlert>[];
    for (final s in statuses) {
      final level = s.level;
      if (level == BudgetLevel.ok) continue;
      final key = 'budget:${s.budget.id}:${s.month.toIso()}:${level.name}';
      if (alreadySent.contains(key)) continue;
      final name = '${s.category.emoji} ${s.category.name}';
      alerts.add(
        level == BudgetLevel.exceeded
            ? OneTimeAlert(
                key: key,
                title: 'Te pasaste del presupuesto de $name',
                body:
                    'Llevas ${MoneyFormatter.format(s.spent)} de '
                    '${MoneyFormatter.format(s.limit)} este mes.',
              )
            : OneTimeAlert(
                key: key,
                title: 'Llevas el ${s.percentUsed} % del presupuesto de $name',
                body:
                    'Te quedan ${MoneyFormatter.format(s.remaining)} este mes.',
              ),
      );
    }
    return alerts;
  }
}

/// Programa y muestra notificaciones del sistema. La implementación real usa
/// flutter_local_notifications; las pruebas usan una falsa.
abstract interface class NotificationScheduler {
  /// Pide permiso al usuario (Android 13+). Devuelve si quedó concedido.
  Future<bool> requestPermission();

  /// Reemplaza TODOS los recordatorios programados por [reminders].
  Future<void> replaceScheduled(List<Reminder> reminders);

  Future<void> showNow(OneTimeAlert alert);

  /// Quita los recordatorios programados (al desactivar notificaciones).
  Future<void> cancelScheduled();
}

/// Registro de avisos únicos ya enviados.
abstract interface class NotificationLog {
  Future<Set<String>> sentKeys();

  /// Marca [key] como enviado. Devuelve `false` si ya lo estaba (otra
  /// llamada se adelantó): así un aviso nunca se envía dos veces.
  Future<bool> markSent(String key);
}

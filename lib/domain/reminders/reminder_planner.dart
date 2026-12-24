import '../../core/local_date.dart';
import '../../core/money/money_formatter.dart';
import '../budgets/budget.dart';
import '../cards/card.dart';
import '../loans/loan.dart';
import '../recurring/recurring.dart';
import 'notification_preferences.dart';

/// De qué es un aviso: decide su canal de Android.
enum ReminderKind { recurring, card, backup, budget, sheets }

/// La parte de la app que abre un aviso al tocarlo.
enum ReminderPlace { recurring, card, loan, budgets, backups, sheets, home }

/// A dónde lleva un aviso al tocarlo. Regla del usuario: cada aviso abre el
/// lugar donde está lo que hay que revisar o cambiar; si eso no se puede,
/// la pestaña más cercana.
final class ReminderTarget {
  const ReminderTarget(this.place, [this.id]);

  final ReminderPlace place;

  /// La tarjeta o el préstamo, si el aviso es de uno.
  final String? id;

  /// Lo que viaja dentro del aviso.
  String encode() => id == null ? place.name : '${place.name}:$id';

  /// Lee lo que guardó el aviso. Entiende también los avisos de versiones
  /// anteriores, que solo guardaban su clase; lo que no entienda abre Inicio.
  static ReminderTarget decode(String? payload) {
    if (payload == null) return const ReminderTarget(ReminderPlace.home);
    final cut = payload.indexOf(':');
    final name = cut < 0 ? payload : payload.substring(0, cut);
    final id = cut < 0 ? null : payload.substring(cut + 1);
    final place =
        ReminderPlace.values.asNameMap()[name] ??
        _before[name] ??
        ReminderPlace.home;
    // Solo un id con forma de id: nunca cambia la ruta que se abre.
    final safe = id != null && _id.hasMatch(id) ? id : null;
    return ReminderTarget(place, safe);
  }

  static final _id = RegExp(r'^[A-Za-z0-9_-]{1,64}$');
  static const _before = {
    'backup': ReminderPlace.backups,
    'budget': ReminderPlace.budgets,
  };

  @override
  bool operator ==(Object other) =>
      other is ReminderTarget && other.place == place && other.id == id;

  @override
  int get hashCode => Object.hash(place, id);

  @override
  String toString() => encode();
}

/// Notificación local programada para una fecha y hora.
final class Reminder {
  const Reminder({
    required this.id,
    required this.at,
    required this.kind,
    required this.title,
    required this.body,
    required this.target,
  });

  final int id;
  final DateTime at;
  final ReminderKind kind;

  /// Lo que abre al tocarlo.
  final ReminderTarget target;
  final String title;
  final String body;

  /// Se repite solo, aunque la app no se vuelva a abrir.
  bool get repeatsWeekly => kind == ReminderKind.backup;

  @override
  String toString() => '$at · $title · $body';
}

/// Aviso inmediato que se envía una sola vez (se registra su [key]).
final class OneTimeAlert {
  const OneTimeAlert({
    required this.key,
    required this.title,
    required this.body,
    this.kind = ReminderKind.budget,
    this.target = const ReminderTarget(ReminderPlace.budgets),
  });

  final String key;
  final ReminderKind kind;

  /// Lo que abre al tocarlo.
  final ReminderTarget target;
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

  /// Días de anticipación para el pago de tarjeta y la cuota de un préstamo.
  static const cardNoticeDays = 3;

  static DateTime _at(LocalDate d) => DateTime(d.year, d.month, d.day, hour);

  static List<Reminder> plan({
    required DateTime now,
    required Iterable<RecurringRule> rules,
    required Iterable<CardSummary> cards,
    Iterable<Loan> loans = const [],
    NotificationPreferences preferences = const NotificationPreferences(),
    bool remindBackup = false,
  }) {
    final today = LocalDate.fromDateTime(now);
    final horizon = today.addDays(horizonDays);
    final drafts =
        <
          ({
            DateTime at,
            ReminderKind kind,
            ReminderTarget target,
            String title,
            String body,
          })
        >[];
    if (!preferences.recurring) {
      rules = const [];
      loans = const [];
    }
    if (!preferences.other) cards = const [];

    const toRecurring = ReminderTarget(ReminderPlace.recurring);
    void add(
      LocalDate day,
      ReminderKind kind,
      String title,
      String body, {
      ReminderTarget target = toRecurring,
    }) {
      final at = _at(day);
      if (at.isAfter(now)) {
        drafts.add((
          at: at,
          kind: kind,
          target: target,
          title: title,
          body: body,
        ));
      }
    }

    // Recurrentes por confirmar que ya vencieron: un solo aviso.
    final overdue = RecurrenceRules.pending(rules, today.addDays(-1)).length;
    if (overdue > 0) {
      final next = _at(today).isAfter(now) ? today : today.addDays(1);
      add(
        next,
        ReminderKind.recurring,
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
          ReminderKind.recurring,
          '${r.type.label} pendiente: ${r.title}',
          '${MoneyFormatter.format(r.amount)} · Toca para confirmarlo.',
        );
      }
    }

    // Cuotas de préstamos: unos días antes y el mismo día. La que ya venció
    // se recuerda una vez más.
    for (final l in LoanRules.active(loans)) {
      final toLoan = ReminderTarget(ReminderPlace.loan, l.id);
      for (final i in l.schedule) {
        final notice = i.dueDate.addDays(-cardNoticeDays);
        if (notice.isAfter(horizon)) break;
        final body =
            '${MoneyFormatter.format(i.total)} · Toca para registrarla.';
        if (i.dueDate.isBefore(today)) {
          add(
            _at(today).isAfter(now) ? today : today.addDays(1),
            ReminderKind.recurring,
            'Tienes vencida la cuota de ${l.name}',
            'Si ya la pagaste, regístrala.',
            target: toLoan,
          );
          // Las siguientes se calculan como si esta se pagara.
          break;
        }
        add(
          notice,
          ReminderKind.recurring,
          'La cuota de ${l.name} vence en $cardNoticeDays días',
          body,
          target: toLoan,
        );
        add(
          i.dueDate,
          ReminderKind.recurring,
          'Hoy vence la cuota de ${l.name}',
          body,
          target: toLoan,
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
      final toCard = ReminderTarget(ReminderPlace.card, c.account.id);
      add(
        due.addDays(-cardNoticeDays),
        ReminderKind.card,
        'Tu tarjeta ${c.account.name} vence en $cardNoticeDays días',
        'Pago sugerido: $value.',
        target: toCard,
      );
      add(
        due,
        ReminderKind.card,
        'Hoy vence el pago de ${c.account.name}',
        'Pago sugerido: $value.',
        target: toCard,
      );
    }

    if (preferences.backup && remindBackup) {
      drafts.add((
        at: preferences.nextBackupReminder(now),
        kind: ReminderKind.backup,
        target: const ReminderTarget(ReminderPlace.backups),
        title: 'Haz tu copia de seguridad',
        body:
            'Tus datos solo están en este teléfono. Guarda una copia para no '
            'perderlos.',
      ));
    }

    drafts.sort((a, b) => a.at.compareTo(b.at));
    return [
      for (final (i, d) in drafts.indexed)
        Reminder(
          id: i + 1,
          at: d.at,
          kind: d.kind,
          title: d.title,
          body: d.body,
          target: d.target,
        ),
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

  /// ¿El teléfono deja a la app mostrar notificaciones?
  Future<bool> isAllowed();

  /// Abre los ajustes de notificaciones de la app en el teléfono.
  Future<void> openSettings();

  /// Avisos que el usuario toca, también el que abrió la app.
  Stream<ReminderTarget> get taps;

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

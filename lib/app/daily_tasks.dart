import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/year_month.dart';
import '../domain/backup/backup_reminder.dart';
import '../domain/backup/drive_backup.dart';
import '../domain/budgets/budget.dart';
import '../domain/reminders/reminder_planner.dart';
import 'di.dart';
import 'drive_backup.dart';

/// Resultado de las tareas al abrir o volver a la app.
typedef DailyTasksResult = ({int fees, int recurring});

/// Tareas que se ejecutan al abrir o volver a la app. Todas son
/// idempotentes: ejecutarlas varias veces no duplica nada.
final dailyTasksProvider = Provider<DailyTasks>(DailyTasks.new);

final class DailyTasks {
  DailyTasks(this._ref);

  final Ref _ref;

  /// Registra cuotas de manejo y recurrentes automáticos vencidos.
  Future<DailyTasksResult> generateDue() async {
    final today = todayOf(_ref);
    final fees = await _ref.read(cardRepositoryProvider).generateDueFees(today);
    final rules = _ref.read(recurringRepositoryProvider);
    // Las que quedaron en una fecha lejana por un error anterior (D85).
    await rules.repairDates(today);
    final recurring = await rules.generateAutomatic(today);
    // Lo descartado en la bandeja se borra a los 30 días (D66).
    await _ref
        .read(detectedRepositoryProvider)
        .purgeDiscarded(_ref.read(clockProvider).now());
    // Y los movimientos eliminados, también a los 30 días (D76).
    await _ref.read(deletedPurgeProvider).run(_ref.read(clockProvider).now());
    // Archivos de comprobantes sin dueño y temporales (D84).
    try {
      await _ref
          .read(attachmentCleanerProvider)
          .run(_ref.read(clockProvider).now());
    } on Object catch (e) {
      debugPrint('Limpieza de comprobantes: ${e.runtimeType}');
    }
    return (fees: fees, recurring: recurring);
  }

  /// Reprograma los recordatorios y envía los avisos de presupuesto
  /// pendientes. Las notificaciones son complementarias: un fallo aquí nunca
  /// debe afectar el uso de la app.
  Future<void> syncNotifications() async {
    try {
      final scheduler = _ref.read(notificationSchedulerProvider);
      final profile = await _ref.read(profileRepositoryProvider).get();
      if (!profile.notificationsEnabled) {
        await scheduler.cancelScheduled();
        return;
      }
      final preferences = await _ref
          .read(notificationPreferencesRepositoryProvider)
          .watch()
          .first;
      final transactions = await _ref
          .read(ledgerRepositoryProvider)
          .watchTransactions()
          .first;
      final now = _ref.read(clockProvider).now();
      final drive = await _ref.read(driveBackupRepositoryProvider).load();
      final reminders = ReminderPlanner.plan(
        now: now,
        rules: await _ref.read(recurringRepositoryProvider).watchRules().first,
        cards: await _ref.read(cardRepositoryProvider).watchCards().first,
        loans: await _ref.read(loanRepositoryProvider).watchLoans().first,
        preferences: preferences,
        remindBackup:
            !DriveBackupRules.isCovered(drive, now) &&
            BackupReminder.isWorthIt(
              movementCount: transactions.length,
              lastBackup: await _ref
                  .read(securityRepositoryProvider)
                  .lastBackupAt(),
            ),
      );

      final categories = await _ref
          .read(categoryRepositoryProvider)
          .watchAll()
          .first;
      final statuses = BudgetRules.statuses(
        budgets: await _ref.read(budgetRepositoryProvider).watchAll().first,
        categories: {for (final c in categories) c.id: c},
        transactions: transactions,
        month: YearMonth.of(todayOf(_ref)),
      );
      final log = _ref.read(notificationLogProvider);
      final alerts = preferences.other
          ? ReminderPlanner.budgetAlerts(statuses, await log.sentKeys())
          : const <OneTimeAlert>[];

      if (reminders.isEmpty && alerts.isEmpty) {
        await scheduler.cancelScheduled();
        return;
      }
      await scheduler.replaceScheduled(reminders);
      // Sin permiso no se verían, y quedarían como ya enviados.
      if (alerts.isEmpty || !await scheduler.isAllowed()) return;
      for (final alert in alerts) {
        if (await log.markSent(alert.key)) await scheduler.showNow(alert);
      }
    } on Object catch (e) {
      debugPrint(
        'No se pudieron actualizar las notificaciones: ${e.runtimeType}',
      );
    }
  }
}

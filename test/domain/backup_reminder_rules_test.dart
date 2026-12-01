import 'package:finanzas_app/domain/backup/backup_reminder.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 1, 10);

  BackupReminderReason? due({
    int movements = 50,
    DateTime? lastBackup,
    DateTime? snoozedUntil,
  }) => BackupReminder.due(
    movementCount: movements,
    lastBackup: lastBackup,
    snoozedUntil: snoozedUntil,
    now: now,
  );

  group('recordatorio de copia de seguridad', () {
    test('sin movimientos no hay nada que proteger', () {
      expect(due(movements: 0), isNull);
      expect(due(movements: 0, lastBackup: DateTime(2020)), isNull);
    });

    test('sin ninguna copia, se pide desde los 10 movimientos', () {
      expect(due(movements: 9), isNull);
      expect(due(movements: 10), BackupReminderReason.neverBackedUp);
    });

    test('con copia, se pide cuando tiene 30 días o más', () {
      expect(
        due(lastBackup: now.subtract(const Duration(days: 29, hours: 23))),
        isNull,
      );
      expect(
        due(lastBackup: now.subtract(const Duration(days: 30))),
        BackupReminderReason.outdated,
      );
    });

    test('una copia reciente vale aunque haya pocos movimientos', () {
      expect(
        due(movements: 3, lastBackup: now.subtract(const Duration(days: 40))),
        BackupReminderReason.outdated,
      );
      expect(due(movements: 3, lastBackup: now), isNull);
    });

    test('"Más tarde" lo oculta hasta la fecha indicada', () {
      final old = now.subtract(const Duration(days: 90));
      expect(
        due(lastBackup: old, snoozedUntil: now.add(const Duration(hours: 1))),
        isNull,
      );
      expect(
        due(lastBackup: old, snoozedUntil: now),
        BackupReminderReason.outdated,
      );
      expect(
        due(snoozedUntil: now.subtract(const Duration(days: 1))),
        BackupReminderReason.neverBackedUp,
      );
    });
  });
}

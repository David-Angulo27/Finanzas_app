import 'package:finanzas_app/domain/reminders/reminder_planner.dart';

/// Registra lo que se habría programado, sin tocar el sistema.
final class FakeNotificationScheduler implements NotificationScheduler {
  List<Reminder> scheduled = const [];
  final shown = <OneTimeAlert>[];
  int permissionRequests = 0;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return true;
  }

  @override
  Future<void> replaceScheduled(List<Reminder> reminders) async =>
      scheduled = reminders;

  @override
  Future<void> showNow(OneTimeAlert alert) async => shown.add(alert);

  @override
  Future<void> cancelScheduled() async => scheduled = const [];
}

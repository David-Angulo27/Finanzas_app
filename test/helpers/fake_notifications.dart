import 'dart:async';

import 'package:finanzas_app/domain/reminders/reminder_planner.dart';

/// Registra lo que se habría programado, sin tocar el sistema.
final class FakeNotificationScheduler implements NotificationScheduler {
  List<Reminder> scheduled = const [];
  final shown = <OneTimeAlert>[];
  int permissionRequests = 0;
  bool allowed = true;

  /// Lo que responde el usuario cuando el teléfono pregunta.
  bool grants = true;
  int settingsOpened = 0;
  final tapped = StreamController<ReminderTarget>.broadcast();

  @override
  Stream<ReminderTarget> get taps => tapped.stream;

  @override
  Future<bool> isAllowed() async => allowed;

  @override
  Future<void> openSettings() async => settingsOpened++;

  @override
  Future<bool> requestPermission() async {
    permissionRequests++;
    return allowed = grants;
  }

  @override
  Future<void> replaceScheduled(List<Reminder> reminders) async =>
      scheduled = reminders;

  @override
  Future<void> showNow(OneTimeAlert alert) async => shown.add(alert);

  @override
  Future<void> cancelScheduled() async => scheduled = const [];
}

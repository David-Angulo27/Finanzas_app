import 'package:finanzas_app/data/io/phone_permissions.dart';

/// Ajustes del teléfono de mentira.
final class FakePhonePermissions implements PhonePermissions {
  NotificationPrompt prompt = NotificationPrompt.unknown;
  int settingsOpened = 0;

  @override
  Future<NotificationPrompt> notificationPrompt() async => prompt;

  @override
  Future<void> openAppSettings() async => settingsOpened++;
}

import 'package:finanzas_app/data/io/capture_bridge.dart';
import 'package:finanzas_app/data/io/phone_permissions.dart';

/// Ajustes del teléfono de mentira.
final class FakePhonePermissions implements PhonePermissions {
  NotificationPrompt prompt = NotificationPrompt.unknown;
  int settingsOpened = 0;

  @override
  Future<NotificationPrompt> notificationPrompt() async => prompt;

  @override
  Future<void> openAppSettings() async => settingsOpened++;

  /// Por defecto ya concedida: las pruebas que no son de la cámara no la
  /// piden.
  bool camera = true;

  /// Lo que contesta el teléfono al preguntar.
  PhoneAnswer cameraAnswer = PhoneAnswer.granted;
  int cameraAsked = 0;

  @override
  Future<bool> cameraGranted() async => camera;

  @override
  Future<PhoneAnswer> askCamera() async {
    cameraAsked++;
    if (cameraAnswer == PhoneAnswer.granted) camera = true;
    return cameraAnswer;
  }
}

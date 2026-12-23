import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/di.dart';
import '../../data/io/capture_bridge.dart';
import '../../data/io/phone_permissions.dart';
import '../../shared/widgets/dialogs.dart';
import '../capture/capture_providers.dart';
import 'permission_texts.dart';
import 'presentation/disclosure_page.dart';
import 'presentation/permission_sheet.dart';

/// Qué se puede hacer con el permiso de notificaciones.
enum NotificationAccess {
  granted,

  /// El teléfono puede preguntar.
  askable,

  /// Ya no pregunta: solo se cambia en los ajustes.
  blocked,
}

final notificationAccessProvider = FutureProvider<NotificationAccess>((
  ref,
) async {
  final security = ref.watch(securityRepositoryProvider);
  final phone = ref.watch(phonePermissionsProvider);
  if (await ref.watch(notificationsAllowedProvider.future)) {
    return NotificationAccess.granted;
  }
  return switch (await phone.notificationPrompt()) {
    NotificationPrompt.none => NotificationAccess.blocked,
    NotificationPrompt.again => NotificationAccess.askable,
    NotificationPrompt.unknown =>
      await security.notificationsRefused()
          ? NotificationAccess.blocked
          : NotificationAccess.askable,
  };
});

/// Pide las notificaciones porque el usuario quiso activarlas: primero se
/// explica y solo después pregunta el teléfono. Devuelve si quedaron
/// permitidas.
Future<bool> requestNotifications(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  Future<NotificationAccess> look() {
    container.invalidate(notificationsAllowedProvider);
    return container.refresh(notificationAccessProvider.future);
  }

  final scheduler = container.read(notificationSchedulerProvider);
  final security = container.read(securityRepositoryProvider);
  final external = container.read(externalActivityProvider);

  final access = await look();
  if (access == NotificationAccess.granted) return true;
  if (!context.mounted) return false;

  final blocked = access == NotificationAccess.blocked;
  await security.setNotificationsOffered();
  if (!context.mounted) return false;
  final accepted = await showPermissionSheet(
    context,
    blocked
        ? PermissionTexts.notificationsBlocked
        : PermissionTexts.notifications,
  );
  if (!accepted) return false;

  await external.run(
    blocked ? scheduler.openSettings : scheduler.requestPermission,
  );
  final granted = await scheduler.isAllowed();
  await security.setNotificationsRefused(refused: !granted);
  await look();
  return granted;
}

/// Ofrece las notificaciones cuando el usuario acaba de crear algo que se
/// puede recordar. Solo una vez en la vida de la app: si dice que no, no se
/// insiste.
Future<void> offerNotifications(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final profile = await container.read(profileRepositoryProvider).get();
    if (!profile.notificationsEnabled) return;
    if (await container
        .read(securityRepositoryProvider)
        .notificationsOffered()) {
      return;
    }
    final access = await container.refresh(notificationAccessProvider.future);
    if (access != NotificationAccess.askable || !context.mounted) return;
    await requestNotifications(context);
  } on Object catch (e) {
    // Ofrecerlas es un extra: lo que se acaba de guardar ya quedó.
    debugPrint('No se pudieron ofrecer las notificaciones: ${e.runtimeType}');
  }
}

/// Si la app tiene la cámara (D102). Se vuelve a leer después de preguntar.
final cameraPermissionProvider = FutureProvider<bool>(
  (ref) => ref.watch(phonePermissionsProvider).cameraGranted(),
);

/// La cámara para una función (D102): si ya está concedida, sigue sin
/// preguntar; si no, explica para qué es [reason] y deja que el teléfono
/// pregunte. Si ya no deja preguntar, ofrece abrir los ajustes. Devuelve si
/// quedó permitida. Con [notifyDenied] en falso no avisa del no (la pantalla
/// que sigue ya lo explica).
Future<bool> requestCameraAccess(
  BuildContext context,
  PermissionText reason, {
  bool notifyDenied = true,
}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final phone = container.read(phonePermissionsProvider);
  final external = container.read(externalActivityProvider);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  try {
    if (await phone.cameraGranted()) return true;
    if (!context.mounted || !await showPermissionSheet(context, reason)) {
      return false;
    }
    var answer = PhoneAnswer.denied;
    await external.run(() async => answer = await phone.askCamera());
    if (answer == PhoneAnswer.blocked &&
        navigator.mounted &&
        await showPermissionSheet(
          navigator.context,
          PermissionTexts.cameraBlocked,
        )) {
      await external.run(phone.openAppSettings);
      // Pudo permitirla allá.
      if (await phone.cameraGranted()) answer = PhoneAnswer.granted;
    }
    container.invalidate(cameraPermissionProvider);
    if (answer == PhoneAnswer.granted) return true;
    if (!notifyDenied) return false;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text(PermissionTexts.cameraDenied)),
      );
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
  return false;
}

/// Explica para qué se leen los SMS que llegan y, solo si se acepta, deja que
/// el teléfono pregunte. Devuelve si quedó permitido.
Future<bool> requestSmsAccess(BuildContext context) => _requestSms(
  context,
  PermissionTexts.smsAccess,
  (bridge) => bridge.askReceiveSms(),
);

/// Lo mismo, para leer una vez los SMS que ya están en el teléfono.
Future<bool> requestSmsImport(BuildContext context) => _requestSms(
  context,
  PermissionTexts.smsImport,
  (bridge) => bridge.askReadSms(),
);

Future<bool> _requestSms(
  BuildContext context,
  Disclosure text,
  Future<PhoneAnswer> Function(CaptureBridge bridge) ask,
) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final bridge = container.read(captureBridgeProvider);
  final external = container.read(externalActivityProvider);
  final messenger = ScaffoldMessenger.of(context);
  final navigator = Navigator.of(context, rootNavigator: true);
  try {
    if (!await showDisclosure(context, text)) return false;
    var answer = PhoneAnswer.denied;
    await external.run(() async => answer = await ask(bridge));
    if (answer == PhoneAnswer.blocked &&
        navigator.mounted &&
        await showPermissionSheet(
          navigator.context,
          PermissionTexts.smsBlocked,
        )) {
      await external.run(
        container.read(phonePermissionsProvider).openAppSettings,
      );
      // Pudo permitirlo allá: si es así, ya no pregunta.
      answer = await ask(bridge);
    }
    container.invalidate(smsPermissionProvider);
    if (answer == PhoneAnswer.granted) return true;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text(PermissionTexts.smsDenied)));
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
  return false;
}

/// Explica qué avisos se leen y, si se acepta, abre el acceso a las
/// notificaciones del teléfono. Devuelve si quedó concedido.
Future<bool> requestCaptureAccess(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final bridge = container.read(captureBridgeProvider);
  final external = container.read(externalActivityProvider);
  final messenger = ScaffoldMessenger.of(context);
  // Sirve aunque la pantalla que lo pidió ya se haya cerrado.
  final navigator = Navigator.of(context, rootNavigator: true);
  try {
    if (!await showDisclosure(context, PermissionTexts.captureAccess)) {
      return false;
    }
    if (await bridge.isAllowed()) return true;
    await external.run(bridge.openPermission);
    container.invalidate(capturePermissionProvider);
    if (await bridge.isAllowed()) return true;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text(PermissionTexts.captureDenied),
          action: SnackBarAction(
            label: 'Ayuda',
            onPressed: () => _helpWithCapture(navigator),
          ),
        ),
      );
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
  return false;
}

Future<void> _helpWithCapture(NavigatorState navigator) async {
  if (!navigator.mounted) return;
  final container = ProviderScope.containerOf(navigator.context, listen: false);
  if (!await showPermissionSheet(
    navigator.context,
    PermissionTexts.captureRestricted,
  )) {
    return;
  }
  await container
      .read(externalActivityProvider)
      .run(container.read(phonePermissionsProvider).openAppSettings);
}

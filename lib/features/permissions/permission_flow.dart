import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/di.dart';
import '../../data/io/phone_permissions.dart';
import '../../shared/widgets/dialogs.dart';
import '../capture/capture_providers.dart';
import 'permission_texts.dart';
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
    debugPrint('No se pudieron ofrecer las notificaciones: $e');
  }
}

/// Explica qué lee la captura automática y, si se acepta, abre el acceso a
/// las notificaciones del teléfono. Devuelve si quedó concedido.
Future<bool> requestCaptureAccess(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final bridge = container.read(captureBridgeProvider);
  final external = container.read(externalActivityProvider);
  final messenger = ScaffoldMessenger.of(context);
  // Sirve aunque la pantalla que lo pidió ya se haya cerrado.
  final navigator = Navigator.of(context, rootNavigator: true);
  try {
    if (!await showPermissionSheet(context, PermissionTexts.captureAccess)) {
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

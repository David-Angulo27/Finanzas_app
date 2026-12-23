import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_lock.dart';
import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../capture/capture_providers.dart';
import '../../capture/presentation/auto_capture_page.dart';
import '../permission_flow.dart';
import '../permission_texts.dart';

/// Ajustes › Privacidad y seguridad › Permisos (D72): todos los que usa la
/// app, para qué y cómo cambiarlos.
class PermissionsPage extends ConsumerStatefulWidget {
  const PermissionsPage({super.key});

  @override
  ConsumerState<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends ConsumerState<PermissionsPage> {
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  /// Abre una pantalla del teléfono; volver de ella no pide el PIN.
  Future<void> _open(Future<void> Function() screen) => _run(() async {
    await ref.read(externalActivityProvider).run(screen);
    if (!mounted) return;
    ref
      ..invalidate(notificationsAllowedProvider)
      ..invalidate(capturePermissionProvider)
      ..invalidate(smsPermissionProvider);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bridge = ref.watch(captureBridgeProvider);
    final notifications = ref.watch(notificationAccessProvider).value;
    final capture = ref.watch(capturePermissionProvider).value;
    final autoStart = ref.watch(captureAutoStartProvider).value;
    final sms = ref.watch(smsPermissionProvider).value;
    final prefs = ref.watch(capturePreferencesProvider).value;
    final biometrics = ref.watch(
      appLockProvider.select((s) => s.settings.biometricsEnabled),
    );
    final notificationsOn = notifications == NotificationAccess.granted;
    final iPhone = defaultTargetPlatform == TargetPlatform.iOS;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Permisos')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.only(bottom: 32)),
        children: [
          const _Section(
            PermissionTexts.choicesTitle,
            PermissionTexts.choicesNote,
          ),
          _Choice(
            key: const Key('permission-notifications'),
            note: PermissionTexts.notificationsNote,
            on: notifications == null ? null : notificationsOn,
            onTap: () => unawaited(
              notificationsOn
                  ? _open(ref.read(notificationSchedulerProvider).openSettings)
                  : _run(() => requestNotifications(context)),
            ),
          ),
          if (bridge.isSupported) ...[
            _Choice(
              key: const Key('permission-sms'),
              note: PermissionTexts.smsNote,
              on: sms,
              detail: (sms ?? false) && !(prefs?.readsSms ?? false)
                  ? 'Está apagado en la app: no se leen al llegar.'
                  : null,
              onTap: () => unawaited(
                sms ?? false
                    ? _open(ref.read(phonePermissionsProvider).openAppSettings)
                    : enableSms(context, ref),
              ),
            ),
            _Choice(
              key: const Key('permission-capture'),
              note: PermissionTexts.captureNote,
              on: capture,
              detail:
                  (capture ?? false) && !(prefs?.readsNotifications ?? false)
                  ? 'Está apagado en la app: no se lee nada.'
                  : null,
              onTap: () => unawaited(
                capture ?? false
                    ? _open(bridge.openPermission)
                    : enableWallet(context, ref),
              ),
            ),
          ],
          if (defaultTargetPlatform == TargetPlatform.android)
            _Choice(
              key: const Key('permission-camera'),
              note: PermissionTexts.cameraNote,
              on: ref.watch(cameraPermissionProvider).value,
              onTap: () => unawaited(
                ref.read(cameraPermissionProvider).value ?? false
                    ? _open(ref.read(phonePermissionsProvider).openAppSettings)
                    : _run(
                        () => requestCameraAccess(
                          context,
                          PermissionTexts.cameraForScan,
                        ),
                      ),
              ),
            ),
          if (autoStart case final autoStart?)
            _Choice(
              key: const Key('permission-auto-start'),
              note: PermissionTexts.autoStartNote,
              on: autoStart,
              onTap: () => unawaited(_open(bridge.openAutoStart)),
            ),
          _Choice(
            key: const Key('permission-biometrics'),
            note: PermissionTexts.biometricsNote,
            on: biometrics,
            onLabel: 'En uso',
            offLabel: 'Sin usar',
            onTap: () => context.go(Routes.security),
          ),
          if (iPhone)
            for (final note in PermissionTexts.iosChoices) _Note(note),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: OutlinedButton.icon(
              key: const Key('permission-phone-settings'),
              onPressed: () => unawaited(
                _open(ref.read(phonePermissionsProvider).openAppSettings),
              ),
              icon: const Icon(Icons.settings_outlined, size: 18),
              label: const Text('Abrir los ajustes del teléfono'),
            ),
          ),
          if (defaultTargetPlatform == TargetPlatform.android) ...[
            const Divider(),
            const _Section(
              PermissionTexts.automaticTitle,
              PermissionTexts.automaticNote,
            ),
            for (final note in PermissionTexts.automatic.values) _Note(note),
          ],
          const Divider(),
          const _Section(PermissionTexts.unusedTitle),
          for (final note
              in iPhone ? PermissionTexts.iosUnused : PermissionTexts.unused)
            _Note(note, color: theme.colorScheme.onSurfaceVariant),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section(this.title, [this.note]);

  final String title;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.secondary,
            ),
          ),
          if (note case final note?)
            Text(note, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note(this.note, {this.color});

  final PermissionNote note;
  final Color? color;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(note.icon, color: color),
    title: Text(note.title),
    subtitle: Text(note.use),
  );
}

class _Choice extends StatelessWidget {
  const _Choice({
    required this.note,
    required this.on,
    required this.onTap,
    this.detail,
    this.onLabel = 'Permitido',
    this.offLabel = 'Sin permitir',
    super.key,
  });

  final PermissionNote note;

  /// Nulo mientras se averigua.
  final bool? on;
  final String? detail;
  final String onLabel;
  final String offLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListTile(
      leading: Icon(note.icon),
      title: Text(note.title),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(note.use),
          if (on case final on?)
            Text(
              on ? onLabel : offLabel,
              style: theme.textTheme.labelLarge?.copyWith(
                color: on ? scheme.primary : scheme.onSurfaceVariant,
              ),
            ),
          if (detail case final detail?)
            Text(detail, style: theme.textTheme.bodySmall),
        ],
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
    );
  }
}

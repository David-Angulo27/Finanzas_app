import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/daily_tasks.dart';
import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/capture_colors.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/reminders/notification_preferences.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../capture/capture_providers.dart';
import '../../capture/presentation/capture_widgets.dart';
import '../../permissions/permission_flow.dart';

/// Configuración → Notificaciones (D66): qué hay por revisar y qué avisos
/// quiere el usuario.
class NotificationsPage extends ConsumerStatefulWidget {
  const NotificationsPage({super.key});

  @override
  ConsumerState<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends ConsumerState<NotificationsPage> {
  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  /// Guarda y reprograma los recordatorios con lo nuevo.
  void _save(NotificationPreferences preferences) => unawaited(
    _run(() async {
      await ref
          .read(notificationPreferencesRepositoryProvider)
          .save(preferences);
      await ref.read(dailyTasksProvider).syncNotifications();
    }),
  );

  void _setAll({required bool enabled}) => unawaited(
    _run(() async {
      if (enabled && !await requestNotifications(context)) return;
      if (!mounted) return;
      await ref
          .read(profileRepositoryProvider)
          .setNotificationsEnabled(enabled: enabled);
      await ref.read(dailyTasksProvider).syncNotifications();
    }),
  );

  void _allow() => unawaited(
    _run(() async {
      if (!await requestNotifications(context) || !mounted) return;
      await ref.read(dailyTasksProvider).syncNotifications();
    }),
  );

  void _openSystemSettings() => unawaited(
    _run(
      () => ref
          .read(externalActivityProvider)
          .run(ref.read(notificationSchedulerProvider).openSettings),
    ),
  );

  Future<void> _pickTime(NotificationPreferences p) async {
    final picked = await showSoftDialog<TimeOfDay>(
      context: context,
      builder: (_) => TimePickerDialog(initialTime: _time(p.backupMinute)),
    );
    if (picked == null) return;
    _save(p.copyWith(backupMinute: picked.hour * 60 + picked.minute));
  }

  static TimeOfDay _time(int minute) =>
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

  static const _weekdays = [
    'Lunes',
    'Martes',
    'Miércoles',
    'Jueves',
    'Viernes',
    'Sábado',
    'Domingo',
  ];

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(
      profileProvider.select((p) => p.value?.notificationsEnabled),
    );
    final p = ref.watch(notificationPreferencesProvider).value;
    if (enabled == null || p == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final access = ref.watch(notificationAccessProvider).value;
    final warning = FinanceColors.of(context).warning;
    ValueChanged<bool>? toggle(
      NotificationPreferences Function(bool value) change,
    ) => enabled ? (v) => _save(change(v)) : null;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Notificaciones')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.only(bottom: 32)),
        children: [
          const _Pending(),
          SwitchListTile(
            key: const Key('notifications-enabled'),
            secondary: const Icon(Icons.notifications_outlined),
            title: const Text('Permitir notificaciones'),
            subtitle: const Text('Se generan en el teléfono; nada sale de él.'),
            value: enabled,
            onChanged: (v) => _setAll(enabled: v),
          ),
          if (enabled && access != null && access != NotificationAccess.granted)
            ListTile(
              key: const Key('notifications-blocked'),
              leading: Icon(Icons.warning_amber_rounded, color: warning),
              title: Text(
                access == NotificationAccess.blocked
                    ? 'Tu teléfono las tiene bloqueadas'
                    : 'Falta tu permiso para avisarte',
                style: TextStyle(color: warning),
              ),
              subtitle: const Text('Toca para permitirlas.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: _allow,
            ),
          const Divider(),
          const _SectionTitle('Movimientos detectados', capture: true),
          SwitchListTile(
            title: const Text('De tu banco'),
            subtitle: const Text('Por SMS o por la app del banco'),
            value: p.sms,
            onChanged: toggle((v) => p.copyWith(sms: v)),
          ),
          SwitchListTile(
            title: const Text('Por Google Wallet'),
            value: p.wallet,
            onChanged: toggle((v) => p.copyWith(wallet: v)),
          ),
          SwitchListTile(
            title: const Text('Posibles coincidencias y duplicados'),
            subtitle: const Text(
              'Cuando parece un recurrente o algo que ya registraste',
            ),
            value: p.matches,
            onChanged: toggle((v) => p.copyWith(matches: v)),
          ),
          ListTile(
            title: const Text('Captura automática'),
            subtitle: const Text(
              'Apagar estos avisos no la apaga: los movimientos siguen '
              'llegando a tu bandeja.',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.capture),
          ),
          const Divider(),
          const _SectionTitle('Recordatorios'),
          SwitchListTile(
            title: const Text('Recurrentes por confirmar'),
            subtitle: const Text('Y las cuotas de tus préstamos'),
            value: p.recurring,
            onChanged: toggle((v) => p.copyWith(recurring: v)),
          ),
          SwitchListTile(
            title: const Text('Copia de seguridad'),
            subtitle: const Text('Una vez por semana'),
            value: p.backup,
            onChanged: toggle((v) => p.copyWith(backup: v)),
          ),
          if (enabled && p.backup) ...[
            ListTile(
              contentPadding: const EdgeInsets.only(left: 32, right: 16),
              title: const Text('Día'),
              trailing: DropdownButton<int>(
                key: const Key('backup-weekday'),
                borderRadius: BorderRadius.circular(AppRadii.field),
                value: p.backupWeekday,
                underline: const SizedBox.shrink(),
                items: [
                  for (final (i, name) in _weekdays.indexed)
                    DropdownMenuItem(value: i + 1, child: Text(name)),
                ],
                onChanged: (v) {
                  if (v != null) _save(p.copyWith(backupWeekday: v));
                },
              ),
            ),
            ListTile(
              key: const Key('backup-time'),
              contentPadding: const EdgeInsets.only(left: 32, right: 16),
              title: const Text('Hora'),
              trailing: Text(
                MaterialLocalizations.of(context)
                    .formatTimeOfDay(_time(p.backupMinute)),
                style: Theme.of(context).textTheme.bodyLarge,
              ),
              onTap: () => unawaited(_pickTime(p)),
            ),
          ],
          SwitchListTile(
            title: const Text('Otros'),
            subtitle: const Text('Pagos de tarjetas y presupuestos'),
            value: p.other,
            onChanged: toggle((v) => p.copyWith(other: v)),
          ),
          const Divider(),
          ListTile(
            leading: const Icon(Icons.tune),
            title: const Text('Sonido y más'),
            subtitle: const Text('En los ajustes de tu teléfono'),
            trailing: const Icon(Icons.open_in_new, size: 20),
            onTap: _openSystemSettings,
          ),
        ],
      ),
    );
  }
}

/// Lo que espera al usuario, con un toque para ir allá.
class _Pending extends ConsumerWidget {
  const _Pending();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = CaptureColors.of(context);
    final detected = ref.watch(captureInboxProvider).length;
    final recurring =
        ref.watch(pendingOccurrencesProvider).length +
        ref.watch(dueLoansProvider).length;
    if (detected + recurring == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Text(
          'Estás al día: no tienes nada por revisar.',
          style: Theme.of(context).textTheme.bodyMedium,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (detected > 0)
            CaptureContainer(
              key: const Key('pending-detected'),
              onTap: () => context.go(Routes.detected),
              child: ListTile(
                leading: ContactlessWalletIcon(color: colors.accent),
                title: Text(
                  'Movimientos detectados',
                  style: TextStyle(color: colors.textStrong),
                ),
                subtitle: Text(
                  'Por revisar',
                  style: TextStyle(color: colors.textSoft),
                ),
                trailing: CaptureBadge('$detected'),
              ),
            ),
          if (detected > 0 && recurring > 0) const SizedBox(height: 12),
          if (recurring > 0)
            Card(
              key: const Key('pending-recurring'),
              margin: EdgeInsets.zero,
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: const Icon(Icons.event_repeat_outlined),
                title: const Text('Recurrentes'),
                subtitle: const Text('Por confirmar'),
                trailing: Text(
                  '$recurring',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                onTap: () => context.go(Routes.recurring),
              ),
            ),
        ],
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.capture = false});

  final String text;
  final bool capture;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: capture
            ? CaptureColors.of(context).accent
            : Theme.of(context).colorScheme.secondary,
      ),
    ),
  );
}

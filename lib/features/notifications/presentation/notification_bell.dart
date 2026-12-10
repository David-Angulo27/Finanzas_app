import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/capture_colors.dart';
import '../../capture/capture_providers.dart';

/// Campana de Inicio, con cuánto hay por revisar: en violeta si hay
/// movimientos detectados (D66).
class NotificationBell extends ConsumerWidget {
  const NotificationBell({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final capture = CaptureColors.of(context);
    final detected = ref.watch(captureInboxProvider).length;
    final total =
        detected +
        ref.watch(pendingOccurrencesProvider).length +
        ref.watch(dueLoansProvider).length;
    return IconButton(
      key: const Key('notification-bell'),
      tooltip: total == 0
          ? 'Notificaciones'
          : 'Notificaciones: $total por revisar',
      onPressed: () => context.go(Routes.homeNotifications),
      icon: Badge(
        isLabelVisible: total > 0,
        backgroundColor: detected > 0 ? capture.accent : scheme.primary,
        textColor: detected > 0 ? capture.onAccent : scheme.onPrimary,
        // El lector de pantalla ya lo dice con el botón.
        label: ExcludeSemantics(child: Text(total > 99 ? '99+' : '$total')),
        child: const Icon(Icons.notifications_outlined),
      ),
    );
  }
}

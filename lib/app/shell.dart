import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/reminders/reminder_planner.dart';
import '../features/capture/capture_providers.dart';
import '../features/capture/presentation/capture_actions.dart';
import '../shared/widgets/dialogs.dart';
import 'account.dart';
import 'daily_tasks.dart';
import 'data_restore.dart';
import 'di.dart';
import 'floating_nav_bar.dart';
import 'router.dart';

/// Estructura principal con navegación inferior. Cada pestaña conserva su
/// propio estado y su pila de navegación.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({required this.navigationShell, super.key});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell>
    with WidgetsBindingObserver {
  StatefulNavigationShell get navigationShell => widget.navigationShell;
  Timer? _syncDebounce;
  StreamSubscription<ReminderKind>? _reminderTaps;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showPendingNotice();
      unawaited(_runDailyTasks());
      unawaited(_readIncoming());
      _reminderTaps = ref
          .read(notificationSchedulerProvider)
          .taps
          .listen(_openReminder);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncDebounce?.cancel();
    unawaited(_reminderTaps?.cancel());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    unawaited(_runDailyTasks());
    unawaited(_readIncoming());
    // Los permisos se pudieron quitar en los ajustes del teléfono.
    ref
      ..invalidate(capturePermissionProvider)
      ..invalidate(notificationsAllowedProvider);
  }

  /// Un mensaje compartido desde otra app se abre para leerlo, y el aviso de
  /// un movimiento detectado abre ese pendiente (D66). Espera a que terminen
  /// de cargar el perfil y la cuenta: antes, esta pantalla puede cambiarse
  /// por el recorrido inicial y se perderían.
  Future<void> _readIncoming() async {
    final profile = ref.read(profileProvider).value;
    final account = ref.read(accountProvider);
    if (!(profile?.onboardingCompleted ?? false) ||
        !account.loaded ||
        account.needsWelcome) {
      return;
    }
    final bridge = ref.read(captureBridgeProvider);
    final detected = await bridge.takeOpened();
    if (!mounted) return;
    if (detected != null) {
      ref
          .read(routerProvider)
          .go(
            detected.isEmpty ? Routes.detected : Routes.detectedItem(detected),
          );
      await bridge.closeNotice(detected);
      if (!mounted) return;
    }
    final text = await ref.read(sharedTextProvider).take();
    if (text == null || !mounted) return;
    ref.read(routerProvider).go(Routes.detected);
    await showPasteMessage(context, text: text);
  }

  /// El usuario tocó un recordatorio.
  void _openReminder(ReminderKind kind) =>
      ref.read(routerProvider).go(switch (kind) {
        ReminderKind.recurring => Routes.recurring,
        ReminderKind.card => Routes.home,
        ReminderKind.backup => Routes.backups,
        ReminderKind.budget => Routes.budgets,
      });

  /// Mensaje pendiente (por ejemplo, el resultado de restaurar una copia).
  void _showPendingNotice() {
    final notice = ref.read(appNoticeProvider.notifier).take();
    if (notice == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(notice), duration: const Duration(seconds: 6)),
    );
  }

  /// Registra cuotas de manejo y recurrentes automáticos vencidos, y
  /// actualiza las notificaciones. Es idempotente: abrir la app varias veces
  /// el mismo día no duplica nada.
  Future<void> _runDailyTasks() async {
    final tasks = ref.read(dailyTasksProvider);
    try {
      final (:fees, :recurring) = await tasks.generateDue();
      final parts = [
        if (fees > 0)
          fees == 1 ? '1 cuota de manejo' : '$fees cuotas de manejo',
        if (recurring > 0)
          recurring == 1
              ? '1 movimiento recurrente'
              : '$recurring movimientos recurrentes',
      ];
      if (parts.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Se registró: ${parts.join(' y ')}')),
        );
      }
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
    await tasks.syncNotifications();
  }

  /// Tras cambios en los datos, reprograma (agrupando cambios seguidos).
  void _scheduleSync() {
    _syncDebounce?.cancel();
    _syncDebounce = Timer(
      const Duration(seconds: 2),
      () => unawaited(ref.read(dailyTasksProvider).syncNotifications()),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Mantiene los datos principales cargados mientras la app está abierta,
    // para que el registro rápido abra al instante con sus valores por defecto.
    ref
      ..watch(accountBalancesProvider)
      ..watch(categoriesProvider)
      ..watch(debitCardsProvider)
      ..watch(transactionsProvider)
      ..watch(cardsProvider)
      ..watch(budgetsProvider)
      ..watch(recurringRulesProvider)
      ..listen(profileProvider, (_, _) => unawaited(_readIncoming()))
      ..listen(accountProvider, (_, _) => unawaited(_readIncoming()))
      ..listen(transactionsProvider, (_, _) => _scheduleSync())
      ..listen(recurringRulesProvider, (_, _) => _scheduleSync())
      ..listen(budgetsProvider, (_, _) => _scheduleSync())
      ..listen(cardsProvider, (_, _) => _scheduleSync());

    return Scaffold(
      // El contenido pasa por debajo de la isla.
      extendBody: true,
      body: _IslandSpace(child: navigationShell),
      bottomNavigationBar: FloatingNavBar(
        selectedIndex: navigationShell.currentIndex,
        onSelected: (index) => navigationShell.goBranch(
          index,
          // Tocar la pestaña activa vuelve a su pantalla inicial.
          initialLocation: index == navigationShell.currentIndex,
        ),
        items: const [
          (
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
            label: 'Inicio',
          ),
          (
            icon: Icons.receipt_long_outlined,
            selectedIcon: Icons.receipt_long,
            label: 'Movimientos',
          ),
          (
            icon: Icons.table_chart_outlined,
            selectedIcon: Icons.table_chart,
            label: 'Datos',
          ),
          (
            icon: Icons.insights_outlined,
            selectedIcon: Icons.insights,
            label: 'Informes',
          ),
          (
            icon: Icons.settings_outlined,
            selectedIcon: Icons.settings,
            label: 'Ajustes',
          ),
        ],
      ),
    );
  }
}

/// Avisa a las pantallas cuánto ocupa la isla, para que el botón de
/// registrar y el final de las listas queden por encima.
class _IslandSpace extends StatelessWidget {
  const _IslandSpace({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(
        viewPadding: media.viewPadding.copyWith(bottom: media.padding.bottom),
      ),
      child: child,
    );
  }
}

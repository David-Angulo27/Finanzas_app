import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../shared/widgets/dialogs.dart';
import 'daily_tasks.dart';
import 'data_restore.dart';
import 'di.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showPendingNotice();
      unawaited(_runDailyTasks());
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncDebounce?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_runDailyTasks());
  }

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
      ..listen(transactionsProvider, (_, _) => _scheduleSync())
      ..listen(recurringRulesProvider, (_, _) => _scheduleSync())
      ..listen(budgetsProvider, (_, _) => _scheduleSync())
      ..listen(cardsProvider, (_, _) => _scheduleSync());

    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) => navigationShell.goBranch(
          index,
          // Tocar la pestaña activa vuelve a su pantalla inicial.
          initialLocation: index == navigationShell.currentIndex,
        ),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Inicio',
          ),
          NavigationDestination(
            icon: Icon(Icons.receipt_long_outlined),
            selectedIcon: Icon(Icons.receipt_long),
            label: 'Movimientos',
          ),
          NavigationDestination(
            icon: Icon(Icons.table_chart_outlined),
            selectedIcon: Icon(Icons.table_chart),
            label: 'Datos',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: 'Informes',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Ajustes',
          ),
        ],
      ),
    );
  }
}

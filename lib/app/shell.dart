import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../data/io/app_shortcuts.dart';
import '../data/io/attachment_picker.dart';
import '../domain/achievements/achievement.dart';
import '../domain/ledger/transaction.dart';
import '../domain/reminders/reminder_planner.dart';
import '../features/achievements/achievement_providers.dart';
import '../features/capture/capture_providers.dart';
import '../features/capture/presentation/capture_actions.dart';
import '../features/capture/presentation/capture_intro.dart';
import '../features/capture/template_updater.dart';
import '../features/transactions/presentation/transaction_editor.dart';
import '../shared/widgets/dialogs.dart';
import 'account.dart';
import 'app_lock.dart';
import 'daily_tasks.dart';
import 'data_restore.dart';
import 'di.dart';
import 'drive_backup.dart';
import 'floating_nav_bar.dart';
import 'home_entrance.dart';
import 'privacy.dart';
import 'reference_rates.dart';
import 'router.dart';
import 'sheets_export.dart';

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
  StreamSubscription<ReminderTarget>? _reminderTaps;
  bool _incomingRead = false;
  bool _newsShown = false;
  bool _readingShortcut = false;
  late final AppShortcuts _shortcuts = ref.read(appShortcutsProvider);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showPendingNotice();
      unawaited(_runDailyTasks());
      unawaited(_readIncoming());
      // La imagen del último resumen compartido (D88) no se guarda.
      unawaited(_clearSummaries());
      _reminderTaps = ref
          .read(notificationSchedulerProvider)
          .taps
          .listen(_openReminder);
      _shortcuts.listen(() {
        // Con la app tapada (por ejemplo, por los ajustes rápidos), se lee
        // al volver.
        if (_inFront) unawaited(_readShortcut());
      });
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _syncDebounce?.cancel();
    unawaited(_reminderTaps?.cancel());
    _shortcuts.stopListening();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      // Al salir enseguida de un cambio, el aviso de antes no debe quedar
      // programado (D85).
      if (_syncDebounce?.isActive ?? false) {
        _syncDebounce!.cancel();
        unawaited(ref.read(dailyTasksProvider).syncNotifications());
      }
      return;
    }
    unawaited(_runDailyTasks());
    unawaited(_readIncoming());
    unawaited(_recoverAttachments());
    // Los permisos se pudieron quitar en los ajustes del teléfono.
    ref
      ..invalidate(capturePermissionProvider)
      ..invalidate(smsPermissionProvider)
      ..invalidate(notificationsAllowedProvider);
  }

  /// Un mensaje compartido desde otra app se abre para leerlo, y el aviso de
  /// un movimiento detectado abre ese pendiente (D66). Espera a que terminen
  /// de cargar el perfil y la cuenta: antes, esta pantalla puede cambiarse
  /// por el recorrido inicial y se perderían.
  Future<void> _readIncoming() async {
    unawaited(_readShortcut());
    if (!_isIn) return;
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
    if (!mounted) return;
    _incomingRead = true;
    if (text == null) {
      if (await _recoverAttachments() || !mounted) return;
      return _showNews();
    }
    ref.read(routerProvider).go(Routes.detected);
    await showPasteMessage(context, text: text);
  }

  /// Un acceso directo (D89): el atajo del ícono o el mosaico de los ajustes
  /// rápidos abre el registro en su tipo. Solo con la app lista, a la vista y
  /// desbloqueada (el PIN y la huella nunca se saltan); mientras tanto el
  /// acceso espera en el teléfono. Sin el recorrido inicial terminado se
  /// descarta.
  Future<void> _readShortcut() async {
    // Al volver a la app, el bloqueo decide primero: todos los observadores
    // del ciclo de vida corren antes que esta microtarea.
    await Future<void>.microtask(() {});
    if (!mounted || _readingShortcut) return;
    final profile = ref.read(profileProvider).value;
    final discard = profile != null && !profile.onboardingCompleted;
    final ready =
        _isIn &&
        ref.read(appLockProvider).status == LockStatus.unlocked &&
        !ref.read(introShowingProvider) &&
        _inFront;
    if (!ready && !discard) return;
    _readingShortcut = true;
    final ShortcutAction? action;
    try {
      action = await _shortcuts.take();
    } finally {
      _readingShortcut = false;
    }
    if (action == null || discard || !mounted) return;
    ref.read(unlockAchievementProvider)(Achievement.oneTap);
    // Con un panel abierto (por ejemplo, un registro a medias) no se abre
    // otro encima.
    if (ModalRoute.isCurrentOf(context) == false) return;
    unawaited(
      showTransactionEditor(
        context,
        initialType: switch (action) {
          ShortcutAction.expense => TransactionType.expense,
          ShortcutAction.income => TransactionType.income,
        },
      ),
    );
  }

  /// La app está a la vista (en las pruebas, sin estado todavía).
  bool get _inFront => switch (WidgetsBinding.instance.lifecycleState) {
    null || AppLifecycleState.resumed => true,
    _ => false,
  };

  /// La foto que se tomó (o lo que se eligió) mientras Android cerraba la app
  /// (D84): si era de un movimiento, queda en él; si era de uno nuevo, se
  /// ofrece registrarlo con ella. Devuelve si había algo.
  Future<bool> _recoverAttachments() async {
    if (!_isIn || ref.read(appLockProvider).status != LockStatus.unlocked) {
      return false;
    }
    final LostAttachments? lost;
    try {
      lost = await ref.read(attachmentPickerProvider).takeLost();
    } on Object {
      return false;
    }
    if (lost == null || lost.files.isEmpty || !mounted) return false;
    final one = lost.files.length == 1;
    if (lost.transactionId case final id?) {
      final repo = ref.read(attachmentRepositoryProvider);
      // Uno que no se puede agregar no deja sin los demás.
      var added = 0;
      Object? error;
      for (final file in lost.files) {
        try {
          await repo.add(id, file);
          added++;
        } on Object catch (e) {
          error ??= e;
          discardFile(file);
        }
      }
      if (!mounted) return true;
      final total = lost.files.length;
      if (error == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              one
                  ? 'Se recuperó tu comprobante: ya está en el movimiento.'
                  : 'Se recuperaron tus comprobantes: ya están en el '
                        'movimiento.',
            ),
          ),
        );
      } else if (added == 0) {
        showErrorSnack(context, error);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Se recuperaron $added de $total comprobantes. '
              '${errorMessage(error)}',
            ),
          ),
        );
      }
      return true;
    }
    final create = await confirmAction(
      context,
      title: one
          ? 'Se recuperó tu comprobante'
          : 'Se recuperaron tus comprobantes',
      message:
          'El teléfono cerró Hoymoni antes de que guardaras el movimiento. '
          '¿Quieres registrarlo ahora con ${one ? 'este comprobante' : 'estos comprobantes'}? '
          'Los demás datos hay que escribirlos otra vez.',
      confirmLabel: 'Registrar',
      cancelLabel: 'Descartar',
    );
    if (create && mounted) {
      await showTransactionEditor(context, files: lost.files);
    } else {
      lost.files.forEach(discardFile);
    }
    return true;
  }

  /// Terminó el recorrido inicial y eligió cómo entrar.
  bool get _isIn {
    final profile = ref.read(profileProvider).value;
    final account = ref.read(accountProvider);
    return (profile?.onboardingCompleted ?? false) &&
        account.loaded &&
        !account.needsWelcome &&
        ref.read(privacyProvider).accepted;
  }

  /// Presenta la captura automática, una sola vez, a quien ya usaba la app
  /// (D66); o le avisa a quien ya la tenía que los SMS ahora se leen con su
  /// propio permiso (D76). Solo con Inicio a la vista: si la app se abrió por un aviso o
  /// para algo más, será la próxima vez.
  Future<void> _showNews() async {
    final prefs = ref.read(capturePreferencesProvider).value;
    if (!_incomingRead || _newsShown) return;
    if (prefs == null) return;
    final isNew = prefs.introSeenAt == null;
    if (!isNew && !prefs.smsInvitePending) return;
    if (!_isIn || !ref.read(captureBridgeProvider).isSupported) return;
    if (ref.read(introShowingProvider) ||
        ref.read(appLockProvider).status != LockStatus.unlocked) {
      return;
    }
    final path = ref
        .read(routerProvider)
        .routerDelegate
        .currentConfiguration
        .uri
        .path;
    if (path != Routes.home || ModalRoute.isCurrentOf(context) == false) return;
    _newsShown = true;
    try {
      final settings = ref.read(captureSettingsRepositoryProvider);
      await settings.markSmsInviteSeen();
      if (isNew) await settings.markIntroSeen(ref.read(clockProvider).now());
    } on Object {
      // Sin poder anotarlo saldría cada vez: mejor no mostrarla.
      return;
    }
    if (mounted) await showCaptureNews(context, smsOnly: !isNew);
  }

  Future<void> _afterUnlock() async {
    unawaited(_readShortcut());
    if (_incomingRead && await _recoverAttachments() || !mounted) return;
    await _showNews();
  }

  /// El usuario tocó un aviso: abre lo suyo (ver [ReminderTarget]).
  void _openReminder(ReminderTarget target) =>
      ref.read(routerProvider).go(reminderRoute(target));

  /// Mensaje pendiente (por ejemplo, el resultado de restaurar una copia).
  void _showPendingNotice() {
    final notice = ref.read(appNoticeProvider.notifier).take();
    if (notice == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(notice), duration: const Duration(seconds: 6)),
    );
  }

  Future<void> _clearSummaries() async {
    try {
      await ref.read(fileSharerProvider).clearSummaries();
    } on Object catch (e) {
      debugPrint('Limpieza de resúmenes: ${e.runtimeType}');
    }
  }

  /// Registra cuotas de manejo y recurrentes automáticos vencidos, y
  /// actualiza las notificaciones. Es idempotente: abrir la app varias veces
  /// el mismo día no duplica nada.
  Future<void> _runDailyTasks() async {
    // Tasas de cambio de referencia, una vez al día (D93). Aparte: no espera
    // a las demás tareas ni las detiene si no hay internet.
    unawaited(ref.read(referenceRatesUpdaterProvider).refreshIfDue());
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
    if (!mounted) return;
    try {
      await ref.read(driveBackupProvider.notifier).keepScheduled();
    } on Object catch (e) {
      debugPrint('Copias en Drive: ${e.runtimeType}');
    }
    if (!mounted) return;
    // Aparte de las copias: si una falla, la otra sigue (D87).
    try {
      await ref.read(sheetsExportProvider.notifier).keepScheduled();
    } on Object catch (e) {
      debugPrint('Hoja de Sheets: ${e.runtimeType}');
    }
    if (!mounted) return;
    final restored = await ref.read(driveRestoreProvider.notifier).resume();
    if (restored != null && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(restored)));
    }
    if (mounted) await ref.read(templateUpdaterProvider).updateIfDue();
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
      ..watch(loansProvider)
      ..listen(profileProvider, (_, _) => unawaited(_readIncoming()))
      ..listen(accountProvider, (_, _) => unawaited(_readIncoming()))
      ..listen(privacyProvider, (_, _) => unawaited(_readIncoming()))
      // La novedad espera a que se vea el inicio.
      ..listen(capturePreferencesProvider, (_, _) => unawaited(_showNews()))
      ..listen(appLockProvider, (_, _) => unawaited(_afterUnlock()))
      ..listen(introShowingProvider, (_, _) {
        unawaited(_readShortcut());
        unawaited(_showNews());
      })
      ..listen(transactionsProvider, (_, _) => _scheduleSync())
      ..listen(recurringRulesProvider, (_, _) => _scheduleSync())
      ..listen(budgetsProvider, (_, _) => _scheduleSync())
      ..listen(loansProvider, (_, _) => _scheduleSync())
      ..listen(cardsProvider, (_, _) => _scheduleSync());

    // Las dos barras de vidrio (la de arriba de cada pestaña y la isla) toman
    // una sola vez lo que hay detrás y lo difuminan juntas: mismo aspecto,
    // menos trabajo por cuadro.
    return BackdropGroup(
      child: Scaffold(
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

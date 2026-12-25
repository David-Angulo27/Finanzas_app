import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/app_lock.dart';
import '../../app/di.dart';
import '../../app/sheets_export.dart';
import '../../data/repositories/drift_achievement_repository.dart';
import '../../domain/achievements/achievement.dart';
import '../capture/capture_providers.dart';

final achievementRepositoryProvider = Provider<AchievementRepository>(
  (ref) => DriftAchievementRepository(ref.watch(databaseProvider)),
);

/// Los logros guardados (D109, D111), en el orden de [Achievement]. Vacío
/// hasta el primer cálculo.
final achievementsProvider = StreamProvider<List<AchievementRecord>>(
  (ref) => ref
      .watch(achievementRepositoryProvider)
      .watchAll()
      .map(
        (records) => records.toList()
          ..sort((a, b) => a.achievement.index.compareTo(b.achievement.index)),
      ),
);

/// Lo guardado de las funciones de Descubre Hoymoni (D111).
final achievementTracesProvider = StreamProvider<AchievementTraces>(
  (ref) => ref.watch(achievementRepositoryProvider).watchTraces(),
);

/// Si hay un widget de Hoymoni en la pantalla de inicio ("A un toque", D111).
/// Se pone fuera de la app: se mira al abrirla y cada vez que vuelve al frente.
final widgetPinnedProvider = AsyncNotifierProvider<WidgetPinned, bool>(
  WidgetPinned.new,
);

final class WidgetPinned extends AsyncNotifier<bool> {
  @override
  Future<bool> build() {
    final lifecycle = AppLifecycleListener(onResume: () => unawaited(_check()));
    ref.onDispose(lifecycle.dispose);
    return _read();
  }

  Future<bool> _read() async {
    final bridge = ref.read(widgetBridgeProvider);
    if (!bridge.isSupported) return false;
    try {
      return await bridge.hasWidget();
    } on Object catch (e) {
      debugPrint('Logros: ${e.runtimeType}');
      return false;
    }
  }

  Future<void> _check() async {
    final pinned = await _read();
    if (ref.mounted && pinned != state.value) state = AsyncData(pinned);
  }
}

/// Lo que se necesita para calcularlos, o `null` mientras algo carga: con
/// datos a medias se reconocería en silencio menos de lo ganado.
final achievementFactsProvider = Provider<AchievementFacts?>((ref) {
  final profile = ref.watch(profileProvider).value;
  final transactions = ref.watch(transactionsProvider).value;
  final backup = ref.watch(backupReminderDatesProvider).value;
  final budgets = ref.watch(budgetsProvider).value;
  final rules = ref.watch(recurringRulesProvider).value;
  final debts = ref.watch(debtsProvider).value;
  final loans = ref.watch(loansProvider).value;
  final plans = ref.watch(allInstallmentPlansProvider).value;
  final capture = ref.watch(captureProgressProvider);
  final traces = ref.watch(achievementTracesProvider).value;
  final lock = ref.watch(appLockProvider);
  final sheets = ref.watch(sheetsExportProvider);
  final widget = ref.watch(widgetPinnedProvider);
  if (traces == null ||
      widget.isLoading ||
      lock.status == LockStatus.loading ||
      sheets.isLoading ||
      profile == null ||
      transactions == null ||
      backup == null ||
      budgets == null ||
      rules == null ||
      debts == null ||
      loans == null ||
      plans == null ||
      capture == null) {
    return null;
  }
  return AchievementFacts(
    today: todayOf(ref),
    mainCurrency: profile.mainCurrencyCode,
    transactions: transactions,
    lastBackup: backup.lastBackup,
    budgets: budgets,
    pendingDetected: capture.pending,
    pendingRecurring: ref.watch(pendingOccurrencesProvider).length,
    handledDetected: capture.handled,
    debts: debts,
    loans: loans,
    installmentPlans: plans,
    hasRecurringRule: rules.isNotEmpty,
    pinEnabled: lock.settings.pinEnabled,
    // Si no se pudo leer, no cuenta: se gana al exportar.
    sheetsExported: switch (sheets.value) {
      final s? => s.lastExportAt != null || s.spreadsheetId != null,
      null => false,
    },
    traces: traces,
    widgetPinned: widget.value ?? false,
  );
});

/// Gana un logro al hacer la acción (D111): agregar al calendario, compartir,
/// exportar, leer un recibo o usar un acceso directo. Un fallo aquí no puede
/// afectar a lo que la persona estaba haciendo.
final unlockAchievementProvider = Provider<void Function(Achievement)>(
  (ref) =>
      (achievement) => unawaited(() async {
        try {
          await ref
              .read(achievementRepositoryProvider)
              .unlock(achievement, ref.read(clockProvider).now());
        } on Object catch (e) {
          debugPrint('Logros: ${e.runtimeType}');
        }
      }()),
);

/// Calcula los logros cuando cambian los datos y guarda lo que subió. Espera
/// un momento: registrar varios movimientos seguidos calcula una sola vez.
final achievementSyncProvider = Provider<void>((ref) {
  Timer? wait;
  ref
    ..onDispose(() => wait?.cancel())
    ..listen(achievementFactsProvider, (_, facts) {
      if (facts == null) return;
      wait?.cancel();
      wait = Timer(const Duration(milliseconds: 600), () async {
        try {
          await ref
              .read(achievementRepositoryProvider)
              .record(
                AchievementRules.counts(facts),
                ref.read(clockProvider).now(),
              );
        } on Object catch (e) {
          debugPrint('Logros: ${e.runtimeType}');
        }
      });
    }, fireImmediately: true);
});

/// Los logros que esperan su celebración en Inicio; vacío si la persona las
/// apagó.
final achievementsToCelebrateProvider = Provider<List<Achievement>>((ref) {
  final on = ref.watch(
    profileProvider.select((p) => p.value?.celebrateAchievements ?? false),
  );
  if (!on) return const [];
  return AchievementRules.toCelebrate(
    ref.watch(achievementsProvider).value ?? const [],
  );
});

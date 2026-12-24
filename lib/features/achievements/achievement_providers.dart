import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/di.dart';
import '../../data/repositories/drift_achievement_repository.dart';
import '../../domain/achievements/achievement.dart';
import '../capture/capture_providers.dart';

final achievementRepositoryProvider = Provider<AchievementRepository>(
  (ref) => DriftAchievementRepository(ref.watch(databaseProvider)),
);

/// Los 8 logros guardados (D109), en el orden de [Achievement]. Vacío hasta
/// el primer cálculo.
final achievementsProvider = StreamProvider<List<AchievementRecord>>(
  (ref) => ref
      .watch(achievementRepositoryProvider)
      .watchAll()
      .map(
        (records) => records.toList()
          ..sort((a, b) => a.achievement.index.compareTo(b.achievement.index)),
      ),
);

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
  if (profile == null ||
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
  );
});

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

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/rates/frankfurter_source.dart';
import '../data/repositories/drift_reference_rates_repository.dart';
import '../domain/rates/reference_rates.dart';
import '../domain/rates/reference_rates_repository.dart';
import 'di.dart';

/// Tasas de referencia automáticas (D93). Las pruebas sustituyen la fuente.
final referenceRatesSourceProvider = Provider<ReferenceRatesSource>(
  (ref) => const FrankfurterSource(),
);

final referenceRatesRepositoryProvider = Provider<ReferenceRatesRepository>(
  (ref) => DriftReferenceRatesRepository(ref.watch(databaseProvider)),
);

/// Las guardadas, por moneda. Vacío si nunca se pidieron o si están apagadas.
final referenceLegsProvider = StreamProvider<Map<String, ReferenceLeg>>((ref) {
  final enabled = ref.watch(profileProvider).value?.autoExchangeRates ?? false;
  if (!enabled) return Stream.value(const {});
  return ref.watch(referenceRatesRepositoryProvider).watch();
});

/// La tasa de referencia entre dos monedas, si la hay.
final referenceRateProvider = Provider.family<ReferenceRate?, (String, String)>(
  (ref, pair) {
    final legs = ref.watch(referenceLegsProvider).value;
    if (legs == null || legs.isEmpty) return null;
    return ReferenceRates.between(legs, pair.$1, pair.$2);
  },
);

final referenceRatesUpdaterProvider = Provider<ReferenceRatesUpdater>(
  ReferenceRatesUpdater.new,
);

/// Resultado de "Actualizar ahora".
enum RefreshOutcome { updated, failed }

final class ReferenceRatesUpdater {
  ReferenceRatesUpdater(this._ref);

  final Ref _ref;
  DateTime? _lastAttempt;
  Future<RefreshOutcome>? _running;

  /// Al abrir la app: una vez al día, solo si están encendidas. Nunca falla:
  /// sin internet, se siguen usando las guardadas y las manuales.
  Future<void> refreshIfDue() async {
    try {
      final profile = await _ref.read(profileRepositoryProvider).get();
      if (!profile.autoExchangeRates) return;
      final due = ReferenceRates.shouldRefresh(
        now: _ref.read(clockProvider).now(),
        lastAttempt: _lastAttempt,
        lastSuccess: await _ref
            .read(referenceRatesRepositoryProvider)
            .lastFetchedAt(),
      );
      if (due) await refreshNow();
    } on Object catch (e) {
      debugPrint('Tasas de referencia: ${e.runtimeType}');
    }
  }

  /// Las pide ya (Ajustes › Tasas de cambio). Una a la vez.
  Future<RefreshOutcome> refreshNow() =>
      _running ??= _refresh().whenComplete(() => _running = null);

  Future<RefreshOutcome> _refresh() async {
    _lastAttempt = _ref.read(clockProvider).now();
    try {
      final legs = await _ref.read(referenceRatesSourceProvider).fetch();
      await _ref
          .read(referenceRatesRepositoryProvider)
          .replaceAll(legs, at: _ref.read(clockProvider).now());
      return RefreshOutcome.updated;
    } on Object catch (e) {
      debugPrint('Tasas de referencia: ${e.runtimeType}');
      return RefreshOutcome.failed;
    }
  }
}

import 'package:drift/drift.dart';

import '../../core/local_date.dart';
import '../../domain/rates/reference_rates.dart';
import '../../domain/rates/reference_rates_repository.dart';
import '../database/app_database.dart';

final class DriftReferenceRatesRepository implements ReferenceRatesRepository {
  DriftReferenceRatesRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<Map<String, ReferenceLeg>> watch() =>
      _db.select(_db.referenceRateTable).watch().map(_toLegs);

  /// Una fila dañada se ignora: son solo una caché.
  static Map<String, ReferenceLeg> _toLegs(List<ReferenceRateRow> rows) {
    final legs = <String, ReferenceLeg>{};
    for (final r in rows) {
      try {
        legs[r.currencyCode] = ReferenceLeg(
          code: r.currencyCode,
          perUsdMicros: r.perUsd,
          date: LocalDate.parse(r.rateDate),
          provider: r.provider,
        );
      } on Object {
        continue;
      }
    }
    return legs;
  }

  @override
  Future<DateTime?> lastFetchedAt() async {
    final latest = _db.referenceRateTable.fetchedAt.max();
    final row = await (_db.selectOnly(
      _db.referenceRateTable,
    )..addColumns([latest])).getSingle();
    // Se guarda en UTC; "hoy" se decide con la hora del teléfono.
    return row.read(latest)?.toLocal();
  }

  @override
  Future<void> replaceAll(List<ReferenceLeg> legs, {required DateTime at}) =>
      _db.transaction(() async {
        await _db.delete(_db.referenceRateTable).go();
        await _db.batch(
          (b) => b.insertAll(_db.referenceRateTable, [
            for (final l in legs)
              ReferenceRateTableCompanion.insert(
                currencyCode: l.code,
                perUsd: l.perUsdMicros,
                rateDate: l.date.toIso(),
                provider: Value(l.provider),
                fetchedAt: at,
              ),
          ]),
        );
      });
}

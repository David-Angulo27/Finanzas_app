import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/money/exchange_rate.dart';
import '../../domain/cards/installment_terms.dart';
import '../../domain/errors.dart';
import '../../domain/rates/saved_rates.dart';
import '../database/app_database.dart';
import 'mappers.dart';

/// Historial de tasas (D67). Las tasas usadas se guardan solas al registrar
/// el movimiento, dentro de su misma transacción de base de datos.
final class DriftRatesRepository implements RatesRepository {
  const DriftRatesRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<SavedExchangeRate>> watchExchangeRates() =>
      (_db.select(_db.exchangeRateTable)..orderBy([
            (r) => OrderingTerm.desc(r.lastUsedAt),
            (r) => OrderingTerm.desc(r.createdAt),
          ]))
          .watch()
          .map(
            (rows) => [
              for (final r in rows)
                SavedExchangeRate(
                  id: r.id,
                  rate: ExchangeRate.of(r.baseCode, r.quoteCode, r.value),
                  lastUsedAt: r.lastUsedAt,
                ),
            ],
          );

  @override
  Stream<List<SavedInterestRate>> watchInterestRates() =>
      (_db.select(_db.interestRateTable)..orderBy([
            (r) => OrderingTerm.desc(r.lastUsedAt),
            (r) => OrderingTerm.desc(r.createdAt),
          ]))
          .watch()
          .map(
            (rows) => [
              for (final r in rows)
                SavedInterestRate(
                  id: r.id,
                  rate: InterestRate(r.value, r.basis),
                  note: r.note,
                  lastUsedAt: r.lastUsedAt,
                ),
            ],
          );

  @override
  Future<void> saveExchangeRate(ExchangeRate rate) => _db
      .into(_db.exchangeRateTable)
      .insert(
        ExchangeRateTableCompanion.insert(
          id: newId(),
          baseCode: rate.base,
          quoteCode: rate.quote,
          value: rate.micros,
          lastUsedAt: DateTime.now(),
        ),
        onConflict: DoUpdate(
          (_) => ExchangeRateTableCompanion(
            lastUsedAt: Value(DateTime.now()),
            updatedAt: Value(DateTime.now()),
          ),
          target: [
            _db.exchangeRateTable.baseCode,
            _db.exchangeRateTable.quoteCode,
            _db.exchangeRateTable.value,
          ],
        ),
      );

  @override
  Future<void> saveInterestRate(InterestRate rate, {String? note}) async {
    if (!rate.isValid) {
      throw const DomainException(
        'La tasa de interés debe ser mayor que 0 % y hasta 100 %.',
      );
    }
    final text = cleanOptional(note);
    if ((text ?? '').length > InstallmentTerms.maxNote) {
      throw const DomainException(
        'La nota admite máximo ${InstallmentTerms.maxNote} caracteres.',
      );
    }
    await _db
        .into(_db.interestRateTable)
        .insert(
          InterestRateTableCompanion.insert(
            id: newId(),
            value: rate.ppm,
            basis: rate.basis,
            note: Value(text),
            lastUsedAt: DateTime.now(),
          ),
          onConflict: DoUpdate(
            (_) => InterestRateTableCompanion(
              // Sin nota nueva se conserva la que tenía.
              note: text == null ? const Value.absent() : Value(text),
              lastUsedAt: Value(DateTime.now()),
              updatedAt: Value(DateTime.now()),
            ),
            target: [_db.interestRateTable.value, _db.interestRateTable.basis],
          ),
        );
  }

  @override
  Future<void> deleteExchangeRate(String id) =>
      (_db.delete(_db.exchangeRateTable)..where((r) => r.id.equals(id))).go();

  @override
  Future<void> deleteInterestRate(String id) =>
      (_db.delete(_db.interestRateTable)..where((r) => r.id.equals(id))).go();
}

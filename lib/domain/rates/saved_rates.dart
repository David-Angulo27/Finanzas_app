import '../../core/money/exchange_rate.dart';
import '../cards/installment_terms.dart';

/// Tasa de cambio usada antes, para elegirla otra vez.
final class SavedExchangeRate {
  const SavedExchangeRate({
    required this.id,
    required this.rate,
    required this.lastUsedAt,
  });

  final String id;
  final ExchangeRate rate;
  final DateTime lastUsedAt;
}

/// Tasa de interés usada antes, con la última nota que la explicaba.
final class SavedInterestRate {
  const SavedInterestRate({
    required this.id,
    required this.rate,
    required this.lastUsedAt,
    this.note,
  });

  final String id;
  final InterestRate rate;
  final DateTime lastUsedAt;
  final String? note;
}

/// Historial de tasas (D67). Vive solo en el teléfono. Son las que la persona
/// usó o escribió; las de referencia que llegan de internet (D93) van aparte,
/// en [ReferenceRatesRepository], y nunca se mezclan con estas.
///
/// Cada movimiento guarda su propia copia de la tasa, así que borrar una de
/// aquí no cambia nada de lo ya registrado.
abstract interface class RatesRepository {
  /// De la usada más recientemente a la más antigua.
  Stream<List<SavedExchangeRate>> watchExchangeRates();

  Stream<List<SavedInterestRate>> watchInterestRates();

  /// Guarda la tasa; si ya estaba, la pone de primera.
  Future<void> saveExchangeRate(ExchangeRate rate);

  Future<void> saveInterestRate(InterestRate rate, {String? note});

  Future<void> deleteExchangeRate(String id);

  Future<void> deleteInterestRate(String id);
}

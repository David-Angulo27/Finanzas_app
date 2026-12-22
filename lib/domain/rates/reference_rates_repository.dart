import 'reference_rates.dart';

/// Las tasas de referencia guardadas en el teléfono (D93).
abstract interface class ReferenceRatesRepository {
  /// Por moneda, frente al dólar.
  Stream<Map<String, ReferenceLeg>> watch();

  /// Cuándo se guardaron por última vez; `null` si nunca.
  Future<DateTime?> lastFetchedAt();

  /// Reemplaza las guardadas por [legs], todo o nada.
  Future<void> replaceAll(List<ReferenceLeg> legs, {required DateTime at});
}

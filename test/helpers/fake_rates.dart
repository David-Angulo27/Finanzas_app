import 'dart:io';

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/data/rates/frankfurter_source.dart';
import 'package:finanzas_app/domain/rates/reference_rates.dart';

/// Sin internet: ninguna prueba sale a la red (D93).
final class OfflineRatesSource implements ReferenceRatesSource {
  const OfflineRatesSource();

  @override
  Future<List<ReferenceLeg>> fetch() async =>
      throw const SocketException('Sin red en las pruebas');
}

/// Devuelve siempre [legs] y cuenta cuántas veces se pidieron.
final class FakeRatesSource implements ReferenceRatesSource {
  FakeRatesSource(this.legs);

  List<ReferenceLeg> legs;
  bool fail = false;
  int calls = 0;

  @override
  Future<List<ReferenceLeg>> fetch() async {
    calls++;
    if (fail) throw const SocketException('Sin red');
    return legs;
  }
}

/// La TRM de prueba: 1 USD = [pesos] COP, del Banco de la República.
ReferenceLeg trm(int pesos, {LocalDate? date}) => ReferenceLeg(
  code: 'COP',
  perUsdMicros: pesos * 1000000,
  date: date ?? LocalDate(2026, 11, 26),
  provider: 'BANREP',
);

import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/data/rates/frankfurter_source.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('La respuesta de Frankfurter (D93)', () {
    test('usa el banco central del país y, si no está, el promedio', () {
      final legs = {
        for (final l in FrankfurterParser.parse('''[
          {"date":"2026-12-22","base":"USD","quote":"COP","rate":3436.03,
           "providers":[{"key":"BCRA","date":"2026-12-18","rate":3430.1},
                        {"key":"BANREP","date":"2026-12-22","rate":3405.7}]},
          {"date":"2026-12-22","base":"USD","quote":"GTQ","rate":7.6498,
           "providers":[{"key":"BCRA","date":"2026-12-18","rate":7.65}]},
          {"date":"2026-12-22","base":"USD","quote":"EUR","rate":0.93405}
        ]'''))
          l.code: l,
      };
      expect(legs['COP']!.perUsdMicros, 3405700000);
      expect(legs['COP']!.provider, 'BANREP');
      expect(legs['COP']!.date, LocalDate(2026, 12, 22));
      expect(legs['GTQ']!.perUsdMicros, 7649800);
      expect(legs['GTQ']!.provider, isNull);
      expect(legs['EUR']!.perUsdMicros, 934050);
    });

    test('descarta lo que no es del catálogo, de otra base o sin sentido', () {
      final legs = FrankfurterParser.parse('''[
        {"date":"2026-12-22","base":"USD","quote":"JPY","rate":150.2},
        {"date":"2026-12-22","base":"EUR","quote":"COP","rate":3600},
        {"date":"2026-12-22","base":"USD","quote":"MXN","rate":-1},
        {"date":"ayer","base":"USD","quote":"BRL","rate":5.6},
        {"date":"2026-12-22","base":"USD","quote":"PEN","rate":"3.47"},
        {"date":"2026-12-22","base":"USD","quote":"CLP","rate":1008.37}
      ]''');
      expect(legs.map((l) => l.code), ['CLP']);
    });

    test('una respuesta que no se entiende falla y no se guarda nada', () {
      for (final body in ['', 'no es json', '{}', '[]', '[1, 2]']) {
        expect(() => FrankfurterParser.parse(body), throwsFormatException);
      }
    });

    test('el número se lee tal como viene, sin cuentas con decimales', () {
      expect(FrankfurterParser.toMicros(3436.03), 3436030000);
      expect(FrankfurterParser.toMicros(6219), 6219000000);
      expect(FrankfurterParser.toMicros(0.123456789), 123457);
      expect(FrankfurterParser.toMicros(0), isNull);
      expect(FrankfurterParser.toMicros(-2), isNull);
    });

    test('la petición no lleva nada de la persona', () {
      final uri = FrankfurterSource.uri;
      expect(uri.scheme, 'https');
      expect(uri.host, 'api.frankfurter.dev');
      expect(uri.queryParameters.keys, {'base', 'quotes', 'expand'});
      expect(uri.queryParameters['base'], 'USD');
      expect(uri.userInfo, isEmpty);
    });
  });
}

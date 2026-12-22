import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/exchange_rate.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/rates/reference_rates.dart';
import 'package:flutter_test/flutter_test.dart';

ReferenceLeg leg(String code, String perUsd, {int day = 22, String? by}) =>
    ReferenceLeg(
      code: code,
      perUsdMicros: ExchangeRate.tryParse(perUsd, 'USD', 'COP')!.micros,
      date: LocalDate(2026, 12, day),
      provider: by,
    );

void main() {
  group('El catálogo de monedas (D93)', () {
    test('COP, USD y EUR conservan el orden de sus tasas', () {
      // Los movimientos ya guardados dependen de este orden.
      expect(ExchangeRate.pairOf('COP', 'USD'), (base: 'USD', quote: 'COP'));
      expect(ExchangeRate.pairOf('USD', 'EUR'), (base: 'EUR', quote: 'USD'));
      expect(ExchangeRate.pairOf('EUR', 'COP'), (base: 'EUR', quote: 'COP'));
    });

    test('cada moneda tiene código único, bandera y un lugar en el orden', () {
      final codes = Currencies.all.map((c) => c.code).toList();
      expect(codes.toSet(), hasLength(codes.length));
      expect(codes.take(3), ['COP', 'USD', 'EUR']);
      for (final c in Currencies.all) {
        expect(c.code, matches(RegExp(r'^[A-Z]{3}$')));
        expect(c.flag, isNotEmpty);
        expect(Currencies.strengthOf(c.code), isNonNegative);
      }
      expect(Currencies.isSupported('XYZ'), isFalse);
      expect(() => Currencies.byCode('XYZ'), throwsArgumentError);
    });

    test('las que no tienen centavos (CLP, PYG) se cuentan en unidades', () {
      expect(Currencies.byCode('CLP').minorUnits, 0);
      expect(Currencies.byCode('PYG').minorUnits, 0);
      final rate = ExchangeRate.tryParse('1.000', 'USD', 'CLP')!;
      expect(rate.convert(const Money(1050, 'USD')), const Money(10500, 'CLP'));
      expect(rate.convert(const Money(10500, 'CLP')), const Money(1050, 'USD'));
    });
  });

  group('Tasa de referencia entre dos monedas', () {
    final legs = {
      'COP': leg('COP', '3.405,7', by: 'BANREP'),
      'EUR': leg('EUR', '0,93405', day: 21, by: 'ECB'),
    };

    test('con el dólar sale directa, de la TRM', () {
      final r = ReferenceRates.between(legs, 'COP', 'USD')!;
      expect(r.rate, ExchangeRate.tryParse('3.405,7', 'USD', 'COP'));
      expect(r.date, LocalDate(2026, 12, 22));
      expect(r.sourceText, 'TRM del Banco de la República');
    });

    test('entre otras dos, cruzada por el dólar y con la fecha más vieja', () {
      final r = ReferenceRates.between(legs, 'COP', 'EUR')!;
      // 3.405,7 / 0,93405 = 3.646,1645…, con 2 decimales como la TRM.
      expect(r.rate.base, 'EUR');
      expect(r.rate.quote, 'COP');
      expect(r.rate.micros, 3646160000);
      expect(r.date, LocalDate(2026, 12, 21));
      expect(r.sources, [
        'Banco Central Europeo',
        'TRM del Banco de la República',
      ]);
    });

    test('se redondea como se publica, según su tamaño', () {
      expect(ReferenceRates.rounded(3646164552), 3646160000);
      expect(ReferenceRates.rounded(3405825000), 3405830000);
      expect(ReferenceRates.rounded(1083912), 1083900);
      expect(ReferenceRates.rounded(1083951), 1084000);
      expect(ReferenceRates.rounded(274251), 274251);
      expect(ReferenceRates.rounded(1), 1);
      // El euro frente al dólar, cruzado: 4 decimales.
      final r = ReferenceRates.between(
        {'EUR': leg('EUR', '0,92259')},
        'USD',
        'EUR',
      )!;
      expect(r.rate.valueText, '1,0839');
    });

    test('sin la moneda o con la misma, no hay', () {
      expect(ReferenceRates.between(legs, 'COP', 'MXN'), isNull);
      expect(ReferenceRates.between(legs, 'COP', 'COP'), isNull);
      expect(ReferenceRates.between(const {}, 'COP', 'USD'), isNull);
    });

    test('sin banco central propio se dice que es un promedio', () {
      final r = ReferenceRates.between(
        {'GTQ': leg('GTQ', '7,6498')},
        'USD',
        'GTQ',
      )!;
      expect(r.sourceText, 'promedio de bancos centrales');
    });

    test('lo que se pide es el catálogo entero, sin el dólar', () {
      expect(ReferenceRates.requested, isNot(contains('USD')));
      expect(ReferenceRates.requested, hasLength(Currencies.all.length - 1));
    });

    test('una tasa sin sentido no se acepta', () {
      expect(
        () => ReferenceLeg(
          code: 'COP',
          perUsdMicros: 0,
          date: LocalDate(2026, 12, 22),
        ),
        throwsArgumentError,
      );
      expect(
        () => ReferenceLeg(
          code: 'USD',
          perUsdMicros: 1000000,
          date: LocalDate(2026, 12, 22),
        ),
        throwsArgumentError,
      );
    });
  });

  group('Cuándo se piden', () {
    final now = DateTime(2026, 12, 22, 9);

    test('la primera vez y una vez al día', () {
      expect(ReferenceRates.shouldRefresh(now: now), isTrue);
      expect(
        ReferenceRates.shouldRefresh(
          now: now,
          lastSuccess: DateTime(2026, 12, 22, 7),
        ),
        isFalse,
      );
      expect(
        ReferenceRates.shouldRefresh(
          now: now,
          lastSuccess: DateTime(2026, 12, 21, 20),
        ),
        isTrue,
      );
    });

    test('sin internet no insiste antes de 6 horas', () {
      expect(
        ReferenceRates.shouldRefresh(
          now: now,
          lastAttempt: DateTime(2026, 12, 22, 5),
        ),
        isFalse,
      );
      expect(
        ReferenceRates.shouldRefresh(
          now: now,
          lastAttempt: DateTime(2026, 12, 22, 2),
        ),
        isTrue,
      );
    });
  });
}

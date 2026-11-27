import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/money/money_formatter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const cop = Currencies.cop;

  group('Money: aritmética exacta con enteros', () {
    test('se guarda en unidad mínima (centavos)', () {
      expect(Money.major(25000, 'COP').minor, 2500000);
    });

    test('gasto: \$1.000.000 - \$100.000 = \$900.000', () {
      final r = Money.major(1000000, 'COP') - Money.major(100000, 'COP');
      expect(r, Money.major(900000, 'COP'));
    });

    test('ingreso: \$1.000.000 + \$200.000 = \$1.200.000', () {
      final r = Money.major(1000000, 'COP') + Money.major(200000, 'COP');
      expect(r, Money.major(1200000, 'COP'));
    });

    test('sin errores de coma flotante (0,1 + 0,2 = 0,3 exacto)', () {
      const a = Money(10, 'USD');
      const b = Money(20, 'USD');
      expect(a + b, const Money(30, 'USD'));
    });

    test('nunca combina monedas distintas en silencio', () {
      expect(
        () => Money.major(1, 'COP') + Money.major(1, 'USD'),
        throwsA(isA<CurrencyMismatchException>()),
      );
      expect(
        () => Money.major(1, 'COP') < Money.major(1, 'EUR'),
        throwsA(isA<CurrencyMismatchException>()),
      );
    });

    test('negación y valor absoluto', () {
      final m = Money.major(500, 'COP');
      expect((-m).isNegative, isTrue);
      expect((-m).abs(), m);
    });
  });

  group('MoneyFormatter.format (convención colombiana)', () {
    test('miles con punto, sin decimales en COP', () {
      expect(MoneyFormatter.format(Money.major(25000, 'COP')), r'$25.000');
      expect(MoneyFormatter.format(Money.major(1000000, 'COP')), r'$1.000.000');
      expect(MoneyFormatter.format(Money.major(999, 'COP')), r'$999');
      expect(MoneyFormatter.format(const Money.zero('COP')), r'$0');
    });

    test('negativos', () {
      expect(MoneyFormatter.format(Money.major(-630000, 'COP')), r'-$630.000');
    });

    test('no oculta centavos reales en COP', () {
      expect(MoneyFormatter.format(const Money(2500050, 'COP')), r'$25.000,50');
    });

    test('USD muestra siempre 2 decimales', () {
      expect(MoneyFormatter.format(const Money(1250, 'USD')), r'US$12,50');
      expect(MoneyFormatter.format(Money.major(1000, 'USD')), r'US$1.000,00');
    });

    test('sin símbolo', () {
      expect(
        MoneyFormatter.format(Money.major(8000, 'COP'), withSymbol: false),
        '8.000',
      );
    });
  });

  group('MoneyFormatter.tryParse (lo que escribe el usuario)', () {
    Money? parse(String s) => MoneyFormatter.tryParse(s, cop);

    test('formatos aceptados', () {
      final expected = Money.major(25000, 'COP');
      expect(parse('25000'), expected);
      expect(parse('25.000'), expected);
      expect(parse(r'$25.000'), expected);
      expect(parse(r' $ 25.000 '), expected);
      expect(parse('1.250.000'), Money.major(1250000, 'COP'));
    });

    test('decimales con coma', () {
      expect(parse('25.000,5'), const Money(2500050, 'COP'));
      expect(parse('8000,25'), const Money(800025, 'COP'));
    });

    test('negativos', () {
      expect(parse('-8.000'), Money.major(-8000, 'COP'));
    });

    test('rechaza textos ambiguos o inválidos en lugar de adivinar', () {
      expect(parse(''), isNull);
      expect(parse(r'$'), isNull);
      expect(parse('abc'), isNull);
      expect(parse('25.5'), isNull, reason: '¿25,5 o 255? ambiguo');
      expect(parse('2.50.000'), isNull);
      expect(parse('1,2,3'), isNull);
      expect(parse('10,123'), isNull, reason: 'más decimales que la moneda');
    });

    test('ida y vuelta: format → parse', () {
      for (final m in [
        Money.major(8000, 'COP'),
        Money.major(1234567, 'COP'),
        const Money(2500050, 'COP'),
        Money.major(-630000, 'COP'),
      ]) {
        expect(parse(MoneyFormatter.format(m)), m);
      }
    });
  });
}

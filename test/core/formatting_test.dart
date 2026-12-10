import 'package:finanzas_app/core/date_labels.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/money_input_formatter.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DateLabels', () {
    final today = LocalDate(2026, 11, 26); // jueves

    test('hoy, ayer y fechas del año', () {
      expect(DateLabels.short(today, today: today), 'Hoy');
      expect(DateLabels.short(LocalDate(2026, 11, 25), today: today), 'Ayer');
      expect(DateLabels.short(LocalDate(2026, 3, 4), today: today), '4 mar');
      expect(
        DateLabels.short(LocalDate(2025, 3, 4), today: today),
        '4 mar 2025',
      );
    });

    test('encabezados con día de la semana', () {
      expect(
        DateLabels.header(LocalDate(2026, 11, 24), today: today),
        'Martes 24 nov',
      );
      expect(
        DateLabels.header(LocalDate(2025, 11, 24), today: today),
        '24 nov 2025',
      );
    });

    test('numérica para tablas', () {
      expect(DateLabels.numeric(LocalDate(2026, 3, 4)), '04/03/2026');
    });
  });

  group('MoneyInputFormatter', () {
    String type(String text, {bool negative = false, int decimals = 2}) =>
        MoneyInputFormatter(maxDecimals: decimals, allowNegative: negative)
            .formatEditUpdate(
              TextEditingValue.empty,
              TextEditingValue(text: text),
            )
            .text;

    test('agrupa miles mientras se escribe', () {
      expect(type('8000'), '8.000');
      expect(type('1250000'), '1.250.000');
      expect(type('25.0000'), '250.000', reason: 'reagrupa puntos escritos');
    });

    test('decimales con coma, limitados', () {
      expect(type('8000,5'), '8.000,5');
      expect(type('8000,555'), '8.000,55');
      expect(type('8000,5', decimals: 0), '8.000');
    });

    /// Como se escribe en el teléfono, tecla por tecla.
    String keys(String text, MoneyInputFormatter formatter) {
      var value = TextEditingValue.empty;
      for (final key in text.split('')) {
        value = formatter.formatEditUpdate(
          value,
          TextEditingValue(
            text: value.text + key,
            selection: TextSelection.collapsed(offset: value.text.length + 1),
          ),
        );
      }
      return value.text;
    }

    test('una tasa se puede escribir con punto o con coma', () {
      final rate = MoneyInputFormatter(maxDecimals: 4, dotAfter: 1);
      expect(keys('1.85', rate), '1,85');
      expect(keys('1,85', rate), '1,85');
      expect(keys('25.6214', rate), '25,6214');
      expect(keys('1.8.5', rate), '1,85', reason: 'solo hay una coma');
      expect(keys(',5', rate), '0,5');
    });

    test('en pesos el punto es de miles; en dólares, de centavos', () {
      final cop = MoneyInputFormatter.forCurrency(Currencies.cop);
      expect(keys('25.000', cop), '25.000');
      expect(keys('1.250.000', cop), '1.250.000');
      final usd = MoneyInputFormatter.forCurrency(Currencies.usd);
      expect(keys('19.99', usd), '19,99');
      expect(keys('19,99', usd), '19,99');
      expect(keys('1500.75', usd), '1.500,75');
      expect(
        keys('19,995', usd),
        '19,99',
        reason: 'un dígito de más no cuenta',
      );
    });

    test('la tasa de cambio en pesos: primero los miles', () {
      final cop = MoneyInputFormatter.forExchange(
        Currencies.cop,
        maxDecimals: 6,
      );
      expect(keys('4.100', cop), '4.100');
      expect(keys('4100', cop), '4.100');
      expect(keys('4100.5', cop), '4.100,5');
      expect(keys('4.100,25', cop), '4.100,25');
      final usd = MoneyInputFormatter.forExchange(
        Currencies.usd,
        maxDecimals: 6,
      );
      expect(keys('1.0834', usd), '1,0834');
    });

    test('corregir en la mitad del número', () {
      final rate = MoneyInputFormatter(maxDecimals: 4, dotAfter: 1);
      final value = rate.formatEditUpdate(
        const TextEditingValue(text: '185'),
        const TextEditingValue(
          text: '1.85',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      expect(value.text, '1,85');
    });

    /// Escribe [key] en la mitad de [text] (la barra es el cursor) y devuelve
    /// cómo queda, con el cursor.
    String insert(String text, String key, MoneyInputFormatter formatter) {
      final at = text.indexOf('|');
      final clean = text.replaceFirst('|', '');
      final value = formatter.formatEditUpdate(
        TextEditingValue(
          text: clean,
          selection: TextSelection.collapsed(offset: at),
        ),
        TextEditingValue(
          text: clean.replaceRange(at, at, key),
          selection: TextSelection.collapsed(offset: at + key.length),
        ),
      );
      return value.text.replaceRange(
        value.selection.baseOffset,
        value.selection.baseOffset,
        '|',
      );
    }

    test('el cursor se queda donde se está corrigiendo', () {
      final cop = MoneyInputFormatter.forCurrency(Currencies.cop);
      final rate = MoneyInputFormatter(maxDecimals: 4, dotAfter: 1);
      expect(insert('25.0|00', '7', cop), '250.7|00');
      expect(insert('|500', '2', cop), '2|.500');
      expect(insert('1|85', ',', rate), '1,|85');
      expect(insert('1|85', '.', rate), '1,|85');
      expect(insert('1,8|5', '7', rate), '1,87|5');
      // Con todos los decimales llenos se puede seguir corrigiendo.
      expect(insert('1,8|523', '9', rate), '1,89|52');
      expect(insert('1,85|', '2', rate), '1,852|');
      expect(insert('|5', '0', cop), '|5');
      expect(insert('|5', ',', rate), '0,|5');
    });

    test('borrar en la mitad', () {
      final cop = MoneyInputFormatter.forCurrency(Currencies.cop);
      final value = cop.formatEditUpdate(
        const TextEditingValue(
          text: '1.234.567',
          selection: TextSelection.collapsed(offset: 4),
        ),
        const TextEditingValue(
          text: '1.24.567',
          selection: TextSelection.collapsed(offset: 3),
        ),
      );
      expect(value.text, '124.567');
      expect(value.selection.baseOffset, 2);

      // Cambiar la primera cifra: se borra y se escribe otra.
      String replaceFirst(String text, String key, MoneyInputFormatter f) {
        final erased = f.formatEditUpdate(
          TextEditingValue(
            text: text,
            selection: const TextSelection.collapsed(offset: 1),
          ),
          TextEditingValue(
            text: text.substring(1),
            selection: const TextSelection.collapsed(offset: 0),
          ),
        );
        expect(erased.selection.baseOffset, 0);
        return f
            .formatEditUpdate(
              erased,
              TextEditingValue(
                text: '$key${erased.text}',
                selection: const TextSelection.collapsed(offset: 1),
              ),
            )
            .text;
      }

      expect(replaceFirst('10.500', '2', cop), '20.500');
      expect(
        replaceFirst(
          '1,85',
          '2',
          MoneyInputFormatter(maxDecimals: 4, dotAfter: 1),
        ),
        '2,85',
      );
    });

    test('ignora letras y ceros a la izquierda', () {
      expect(type(r'$ 00123abc'), '123');
    });

    test('negativos solo si se permiten', () {
      expect(type('-5000'), '5.000');
      expect(type('-5000', negative: true), '-5.000');
    });
  });
}

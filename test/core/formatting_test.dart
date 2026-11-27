import 'package:finanzas_app/core/date_labels.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money_input_formatter.dart';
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

    test('ignora letras y ceros a la izquierda', () {
      expect(type(r'$ 00123abc'), '123');
    });

    test('negativos solo si se permiten', () {
      expect(type('-5000'), '5.000');
      expect(type('-5000', negative: true), '-5.000');
    });
  });
}

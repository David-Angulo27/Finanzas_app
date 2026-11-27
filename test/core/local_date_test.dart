import 'package:finanzas_app/core/local_date.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('formato ISO y lectura de ida y vuelta', () {
    final d = LocalDate(2026, 3, 7);
    expect(d.toIso(), '2026-03-07');
    expect(LocalDate.parse('2026-03-07'), d);
  });

  test('rechaza fechas imposibles', () {
    expect(() => LocalDate(2026, 2, 30), throwsArgumentError);
    expect(() => LocalDate.parse('2026-13-01'), throwsFormatException);
    expect(() => LocalDate.parse('26/11/2026'), throwsFormatException);
  });

  test('orden y suma de días (cruza meses y años)', () {
    expect(LocalDate(2026, 12, 31).addDays(1), LocalDate(2027, 1, 1));
    expect(LocalDate(2026, 3, 1).addDays(-1), LocalDate(2026, 2, 28));
    expect(LocalDate(2026, 1, 9).isBefore(LocalDate(2026, 1, 10)), isTrue);
  });
}

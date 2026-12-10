import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/device_ai.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mensajes inventados: nunca poner aquí uno real sin cambiarle los datos.
Money cop(int major) => Money.major(major, 'COP');

void main() {
  const text =
      r'Banco: tu operación de $45.900 con destino RAPPI SAS quedó lista, '
      r'producto *5678. Cuenta 123456789. Saldo $2.000.000';

  AiReading? read(String answer) =>
      AiExtractor.read(answer, text, Currencies.cop);

  test('acepta una respuesta completa, también entre comillas de código', () {
    const answer =
        r'{"tipo":"gasto","importe":"$45.900","comercio":"RAPPI SAS",'
        '"ultimos4":"5678"}';
    for (final a in [answer, '```json\n$answer\n```']) {
      final r = read(a)!;
      expect(r.type, DetectedType.expense);
      expect(r.amount, cop(45900));
      expect(r.merchant, 'RAPPI SAS');
      expect(r.last4, '5678');
    }
  });

  test('lo que no está en el mensaje se ignora', () {
    final r = read(
      r'{"tipo":"gasto","importe":"$99.000","comercio":"RAPPI SAS",'
      '"ultimos4":"1111"}',
    )!;
    expect(r.amount, isNull);
    expect(r.last4, isNull);
    expect(r.merchant, 'RAPPI SAS');
  });

  test('ni un pedazo del valor, ni el saldo', () {
    AiReading? amount(String value) =>
        read('{"tipo":"gasto","importe":"$value","comercio":"RAPPI SAS"}');
    expect(amount('45.900')!.amount, cop(45900));
    expect(amount('45')!.amount, isNull);
    expect(amount('900')!.amount, isNull);
    expect(amount('2.000.000')!.amount, isNull);
  });

  test('una respuesta que no es el JSON pedido no sirve', () {
    for (final a in [
      'El gasto fue de 45.900',
      '[]',
      '{"tipo":"ninguno"}',
      '{"tipo":"compra","importe":"45.900"}',
      '{"tipo":"gasto"}',
      '{"tipo":"gasto","importe":45900}',
      '{"tipo":"gasto","importe":"45.900","nota":"hola"}',
      '{"tipo":"gasto","importe":"45.900"',
    ]) {
      expect(read(a), isNull, reason: a);
    }
  });

  test('la pregunta va sin saldos ni números largos', () {
    final prompt = AiExtractor.readPrompt(text);
    expect(prompt, contains(r'$45.900'));
    expect(prompt, isNot(contains('2.000.000')));
    expect(prompt, isNot(contains('123456789')));
  });

  test('la categoría tiene que ser una de las del usuario', () {
    const mine = ['Alimentación', 'Vivienda'];
    expect(AiExtractor.category('{"categoria":"Vivienda"}', mine), 'Vivienda');
    expect(AiExtractor.category('{"categoria":"Lujos"}', mine), isNull);
    expect(AiExtractor.category('{"categoria":null}', mine), isNull);
    expect(AiExtractor.category('Vivienda', mine), isNull);
  });
}

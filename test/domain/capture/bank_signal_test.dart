import 'dart:io';

import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_pipeline.dart';
import 'package:finanzas_app/domain/capture/parser_template.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mensajes inventados: nunca poner aquí uno real sin cambiarle los datos.
void main() {
  final pipeline = CapturePipeline(
    templates: TemplateSet.parse(
      File('assets/capture/plantillas.json').readAsStringSync(),
      origin: TemplateOrigin.base,
    ),
  );
  CaptureOutcome read(
    String text, {
    String? sender,
    CaptureSource source = CaptureSource.sms,
  }) => pipeline.read(
    RawCapture(
      source: source,
      text: text,
      sender: sender,
      receivedAt: DateTime(2026, 12, 9, 20, 16),
    ),
  );

  const personal = [
    'Pedro te envio 50.000 para el regalo',
    'Pagaste 30.000 en la cena, ya te los paso',
    'Compraste 45.900 en el Exito? te faltó la leche',
    r'Transferiste $120.000 a la cuenta de mi mamá?',
    'Enviaste 20.000 a Laura por el almuerzo, falta lo mío',
    'Ya recibiste los 80.000 de la rifa?',
    'Recibiste 100.000 de Juan por el arriendo?',
    'Parce, el pago del almuerzo fueron 20.000, me consignas',
    'Te hice la transferencia por Nequi de 50.000',
    r'Retiraste $300.000 en el cajero? necesito para el taxi',
    'La compra por 62.000 en la tienda la pagas tú',
    'Mi cuenta de ahorros no sirve, mándame 40.000 a Daviplata',
    'Pagaste 850.000 a tu tarjeta de crédito? hoy es el corte',
    'El banco cerró, te consigno 200.000 mañana',
    'Mamá te mandó 30.000 para las onces',
    'Hiciste una compra de 15.000 en la droguería, guárdame la factura',
    'Abono de 50.000 a lo que te debo, gracias',
  ];

  test('los mensajes personales se descartan', () {
    for (final text in personal) {
      // Desde un celular, con y sin indicativo, y desde un contacto.
      for (final sender in ['3001234567', '+57 300 123 4567', 'Laura']) {
        final outcome = read(text, sender: sender);
        expect(
          outcome,
          isA<CaptureDropped>().having(
            (d) => d.reason,
            'motivo',
            DropReason.notATransaction,
          ),
          reason: '$sender: $text',
        );
      }
    }
  });

  final bank = <(String, String, DetectedType, int)>[
    (
      '85540',
      r'Bancolombia: Compraste $45.900,00 en EXITO LAURELES con tu T.Cred '
          '*1234, el 09/12/2026 a las 20:15. Dudas al 6045109095.',
      DetectedType.expense,
      45900,
    ),
    (
      '85540',
      r'Bancolombia: Transferiste $120.000 desde tu cuenta *5678 a la cuenta '
          '*00012345678 el 09/12/2026 10:21.',
      DetectedType.expense,
      120000,
    ),
    (
      '87400',
      r'Bancolombia le informa Retiro por $300.000 en CAJERO POBLADO. Hora '
          '14:05 09/12/2026 T.Deb *1234.',
      DetectedType.withdrawal,
      300000,
    ),
    (
      '85540',
      'Bancolombia: Recibiste una transferencia por \$500.000 de MARIA LOPEZ '
          'en tu cuenta *5678, el 09/12/2026 a las 09:14.',
      DetectedType.income,
      500000,
    ),
    (
      '85888',
      'DAVIVIENDA: Compra aprobada por \$30.000 con tarjeta terminada en 9876. '
          'Lugar: FARMATODO 12. Fecha 2026/12/09',
      DetectedType.expense,
      30000,
    ),
    (
      '85888',
      'Davivienda: Recibimos tu pago de \$850.000 a la tarjeta *9876.',
      DetectedType.cardPayment,
      850000,
    ),
    (
      '87703',
      'BBVA: Compra por \$89.900 en ZARA con tu tarjeta *4321 el 09/12/2026.',
      DetectedType.expense,
      89900,
    ),
    (
      '87703',
      'BBVA: retiro por \$200.000 en CAJERO CENTRO con tu tarjeta *4321.',
      DetectedType.withdrawal,
      200000,
    ),
    (
      '85676',
      'Banco de Bogota: Compra por \$62.300 en CARULLA 127 con tu tarjeta *2468 '
          '09/12/2026 18:40.',
      DetectedType.expense,
      62300,
    ),
    (
      '85676',
      'Banco de Bogota informa abono de nomina por \$2.450.000 en su cuenta '
          '*1357.',
      DetectedType.income,
      2450000,
    ),
    (
      '85954',
      'Nequi: PEDRO PEREZ te envió \$20.000, ¡qué bien!',
      DetectedType.income,
      20000,
    ),
    (
      '85954',
      'Nequi: Pagaste \$18.500 en TIENDA D1.',
      DetectedType.expense,
      18500,
    ),
    (
      '85327',
      'DaviPlata: Pasaste \$35.000 a LAURA G desde tu DaviPlata.',
      DetectedType.expense,
      35000,
    ),
    (
      '85327',
      'DaviPlata: recibiste \$60.000 de CARLOS R.',
      DetectedType.income,
      60000,
    ),
    (
      // Un nombre en vez de un código.
      'Bancolombia',
      'Pagaste \$74.000 a EPM desde tu cuenta *5678.',
      DetectedType.expense,
      74000,
    ),
    (
      // Desde un celular, pero escrito como lo hace un banco.
      '+573001234567',
      'Banco Falabella: compra por \$99.900 en HOMECENTER con tu tarjeta *8642.',
      DetectedType.expense,
      99900,
    ),
  ];

  test('los de los bancos se detectan, con su tipo y su valor', () {
    for (final (sender, text, type, amount) in bank) {
      final outcome = read(text, sender: sender);
      expect(outcome, isA<CaptureExtracted>(), reason: text);
      final t = (outcome as CaptureExtracted).transaction;
      expect((t.type, t.amount?.minor), (type, amount * 100), reason: text);
      // Sin saber quién escribe, también.
      expect(read(text), isA<CaptureExtracted>(), reason: 'sin remitente');
    }
  });

  test('lo de Wallet, de la app de un banco o pegado no necesita la señal', () {
    const text = 'Pagaste 30.000 en la cena';
    for (final source in [CaptureSource.bankApp, CaptureSource.manual]) {
      expect(read(text, source: source), isA<CaptureExtracted>());
    }
    expect(
      read(
        'TIENDA D1\n\$18.500 con Visa ••1234',
        source: CaptureSource.googleWallet,
      ),
      isA<CaptureExtracted>(),
    );
  });

  test('un código de verificación se descarta, venga de donde venga', () {
    for (final sender in ['85540', '3001234567', null]) {
      expect(
        read(
          r'Bancolombia: tu clave dinámica es 123456 para pagar $45.900',
          sender: sender,
        ),
        isA<CaptureDropped>().having(
          (d) => d.reason,
          'motivo',
          DropReason.sensitive,
        ),
      );
    }
  });
}

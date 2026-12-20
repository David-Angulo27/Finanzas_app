import 'dart:io';

import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_pipeline.dart';
import 'package:finanzas_app/domain/capture/capture_text.dart';
import 'package:finanzas_app/domain/capture/parser_template.dart';
import 'package:finanzas_app/domain/capture/security_filter.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mensajes inventados: nunca poner aquí uno real sin cambiarle los datos.
final received = DateTime(2026, 12, 9, 20, 16);

final pipeline = CapturePipeline(
  templates: TemplateSet.parse(
    File('assets/capture/plantillas.json').readAsStringSync(),
    origin: TemplateOrigin.base,
  ),
);

CaptureOutcome read(String text, CaptureSource source) => pipeline.read(
  RawCapture(
    source: source,
    text: text,
    receivedAt: received,
    sender: source == CaptureSource.sms ? '85540' : null,
  ),
);

/// Por dónde puede llegar el mensaje de un banco.
const sources = [
  CaptureSource.sms,
  CaptureSource.bankApp,
  CaptureSource.manual,
];

const expense = DetectedType.expense;
const withdrawal = DetectedType.withdrawal;

void main() {
  test('compras y retiros con consejos de seguridad se capturan', () {
    for (final (text, type, amount, last4) in [
      (
        r'Bancolombia: Compraste $45.900,00 en RAPPI COLOMBIA con tu T.Cred '
            '*1234, el 09/12/2026 a las 20:15. No compartas tu clave. Si tienes '
            'dudas, llama al 6045109000.',
        expense,
        45900,
        '1234',
      ),
      (
        r'DAVIVIENDA: Compra aprobada por $30.000 con tarjeta terminada en '
            '9876. Lugar: FARMATODO 12. Fecha 2026/12/09. Nunca entregues tus '
            'claves ni codigos de seguridad.',
        expense,
        30000,
        '9876',
      ),
      (
        r'Bancolombia le informa Retiro por $300.000,00 en CAJERO EXITO '
            'COLINA. Hora 14:05 09/12/2026 T.Deb *5678. Recuerde: el banco '
            'nunca le pedira su clave. Inquietudes al 018000931987.',
        withdrawal,
        300000,
        '5678',
      ),
      (
        r'BBVA: Compra por $128.500 en ALKOSTO 4521 con su tarjeta *4321. No '
            'comparta su codigo de verificacion con nadie.',
        expense,
        128500,
        '4321',
      ),
      (
        r'Banco de Bogota: Pagaste $62.300 en EXITO con tu tarjeta débito '
            '*7788 el 9 de diciembre de 2026. Cuida tu clave y cámbiala '
            'periódicamente.',
        expense,
        62300,
        '7788',
      ),
      (
        r'Nequi: Pagaste $18.000 en TIENDA LA 14 con código QR. Nunca '
            'compartas tu clave dinámica ni tu código OTP.',
        expense,
        18000,
        null,
      ),
      (
        r'Daviplata: Retiraste $200.000 en CORRESPONSAL 0437. No le des tu '
            'clave a nadie. Dudas: 601 338 3838.',
        withdrawal,
        200000,
        null,
      ),
      (
        r'Scotiabank Colpatria: Compra por COP 89,900.00 en NETFLIX.COM con '
            'Visa 2468. Ref. 482913. Evita fraudes: no reveles tu token ni tus '
            'contraseñas.',
        expense,
        89900,
        '2468',
      ),
      (
        r'Banco Caja Social: Transferiste $150.000 desde tu cuenta *5566 a '
            'MARIA LOPEZ. Si no fue autorizada por ti, envia BLOQUEO al 85540. '
            'No compartas tus claves.',
        expense,
        150000,
        '5566',
      ),
      (
        r'Falabella: Realizaste una compra por $240.000 en HOMECENTER con tu '
            'CMR *9090, 09-12-2026 18:22. Tu clave es personal e '
            'intransferible. Línea 01 8000 958780.',
        expense,
        240000,
        '9090',
      ),
      (
        r'Av Villas: Retiro por $100.000 en ATM 2231 CENTRO con tu tarjeta '
            '*3344. Tapa el teclado al digitar tu clave. Mas info en '
            'www.avvillas.com.co/seguridad2026',
        withdrawal,
        100000,
        '3344',
      ),
      (
        r'Itau: Compraste 45900 pesos en D1 CALLE 80 con tu tarjeta *1212. '
            'Ante cualquier transacción no autorizada comunícate con nosotros. '
            'No compartas tu PIN.',
        expense,
        45900,
        '1212',
      ),
    ]) {
      for (final source in sources) {
        final outcome = read(text, source);
        expect(outcome, isA<CaptureExtracted>(), reason: '$source\n$text');
        final t = (outcome as CaptureExtracted).transaction;
        expect(
          (t.type, t.amount?.minor, t.last4),
          (type, amount * 100, last4),
          reason: text,
        );
      }
    }
  });

  test('los mensajes con un código se descartan', () {
    for (final text in [
      'Bancolombia: tu código de verificación es 483920. No lo compartas.',
      r'Tu clave dinámica es 123456 para pagar $45.900 en RAPPI.',
      r'DAVIVIENDA: OTP 998877 para tu compra de $45.900 en AMAZON con '
          'tarjeta *1234. Vence en 5 minutos.',
      'Nequi: 483920 es tu código para entrar. Nunca lo compartas.',
      r'BBVA: Para la compra por $128.500 en ALKOSTO con su tarjeta *4321 '
          'digite el token 55667788.',
      'Banco de Bogota: su clave temporal es 4839 y vence a las 20:15.',
      r'Compra en línea por $89.900 en NETFLIX. Código de seguridad: 7731. No '
          'lo compartas con nadie.',
      r'Daviplata: retira $200.000 en el cajero con el código 483920.',
      'Scotiabank Colpatria: Código 483-920. Úsalo para autorizar tu '
          r'transferencia de $150.000.',
      r'Tu código de verificación para la compra por internet de $45.900 en '
          'RAPPI COLOMBIA con tu tarjeta *1234 es 483920',
      'Itau: ingresa 20261209 como contraseña temporal.',
      'Your verification code is 483920',
      // Sin el número a la vista, pero piden verificar.
      r'Autoriza la compra de $45.900 en RAPPI desde la app de tu banco.',
      r'Tienes una compra por $45.900 en AMAZON pendiente por autorizar.',
      r'Compra por $45.900 en AMAZON. Ingresa el código que te enviamos.',
    ]) {
      for (final source in CaptureSource.values) {
        expect(
          read(text, source),
          isA<CaptureDropped>().having(
            (d) => d.reason,
            'motivo',
            DropReason.sensitive,
          ),
          reason: '$source\n$text',
        );
      }
    }
  });

  test('un pago rechazado se descarta aunque traiga un consejo', () {
    for (final text in [
      r'Compra no autorizada por $45.900 en RAPPI. No compartas tu clave.',
      r'Tu compra por $45.900 en RAPPI fue rechazada. Si no fuiste tú, llama '
          'al 6045109000.',
    ]) {
      expect(
        read(text, CaptureSource.sms),
        isA<CaptureDropped>(),
        reason: text,
      );
    }
  });

  group('el filtro solo', () {
    bool sensitive(String text) =>
        SecurityFilter.isSensitive(CaptureText.clean(text));

    test('los números de una compra no son un código', () {
      for (final text in [
        r'Compraste $45.900 en D1 con *1234. Codigo de seguridad: no lo compartas con nadie',
        r'Pagaste $20.000 en OXXO 4455 el 9/12/26 8:05 pm. Banco nunca pide claves',
        r'Retiro por $200.000 cajero 01234 tarjeta *1234. Cambia tu clave cada 3 meses',
        r'Compra $1.250.000 COP ALKOSTO BOGOTA tarjeta 1234 aut 004512. No suministre claves',
        r'BBVA le informa: compra 45900 COP comercio EDS TERPEL 12 tarjeta terminada en 1234 20261209 14:05. Proteja su clave',
        r'Bancolombia: Pagaste $85.000 a ENEL desde producto *9988. Referencia 12345678. No compartas claves ni códigos',
        r'Lulo: Compraste $12.500 en UBER *TRIP. ¿No fuiste tú? Bloquea tu tarjeta en la app y cambia tu clave',
        r'Nu: Compra aprobada por $33.000 en CINE COLOMBIA. Si no la reconoces, entra a la app. No te pediremos códigos',
        r'Banco: Compraste $45.900 en RAPPI, cuotas 12, cupo disponible $4.500.000. No digas tu clave a nadie',
        r'Bancolombia: Transferiste $50.000 a la llave 3001234567 desde tu cuenta *1234. Nunca compartas tu clave dinámica',
        r'Banco Popular: compra por valor de 45900 en TIENDA LA 80 el dia 09 DIC 2026 hora 1405. No preste su clave',
        r'Retiraste $100.000 en el cajero 4521 BANCO DE BOGOTA. Verifica tu saldo en la app. No compartas tu clave.',
        r'Compra por $45.900 en JUSTO Y BUENO CRA 7 1234. No compartas tu clave',
      ]) {
        expect(sensitive(text), isFalse, reason: text);
      }
    });

    test('un código se reconoce aunque el mensaje traiga más números', () {
      for (final text in [
        r'483920 es tu clave dinámica',
        r'Código Bancolombia 483920 para compra de $45.900 en RAPPI',
        r'G-483920 es tu código de verificación de Google',
        r'Tu código de WhatsApp: 483-920',
        r'Su OTP es:483920. Transaccion por $45.900 en AMAZON',
        r'Token 48392011 valido por 5 min para pago $50.000',
        r'Clave para retiro sin tarjeta: 4839. Valor $200.000',
        r'Compra $45.900 RAPPI. CVV dinámico 483, código 483920',
        r'Tu clave temporal es *4839*',
        r'Código de autorización 483920 para tu compra en EXITO por $45.900',
        r'Usa 483920 como código para pagar $45.900 en RAPPI',
        r'Banco: 4839 clave para tu compra por $45.900 en D1',
        r'Pago de $45.900 en RAPPI: 483920 es tu OTP',
        r'La clave dinamica para su transferencia de $150.000 a la cuenta *5678 es 483920',
        r'Compra de $45.900 en RAPPI 483920 es tu código',
        r'Tu codigo es 4 8 3 9 2 0',
        r'Código: 483920 09/12/2026',
        r'Verificación de compra por $45.900. Ingresa a la app para autorizar tu compra',
        r'Tu código de pago en tienda es 2026. Valor $30.000',
      ]) {
        expect(sensitive(text), isTrue, reason: text);
      }
    });
  });
}

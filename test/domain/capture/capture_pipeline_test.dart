import 'dart:convert';
import 'dart:io';

import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_pipeline.dart';
import 'package:finanzas_app/domain/capture/capture_text.dart';
import 'package:finanzas_app/domain/capture/field_finders.dart';
import 'package:finanzas_app/domain/capture/generic_extractor.dart';
import 'package:finanzas_app/domain/capture/merchant_names.dart';
import 'package:finanzas_app/domain/capture/parser_template.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');

/// Mensajes inventados: nunca poner aquí uno real sin cambiarle los datos.
final received = DateTime(2026, 12, 9, 20, 16);

final base = TemplateSet.parse(
  File('assets/capture/plantillas.json').readAsStringSync(),
  origin: TemplateOrigin.base,
);

CaptureOutcome read(
  String text, {
  CaptureSource source = CaptureSource.sms,
  String? sender = '85540',
  List<ParserTemplate>? templates,
  List<CaptureKeyword> keywords = const [],
}) => CapturePipeline(templates: templates ?? base, keywords: keywords).read(
  RawCapture(source: source, text: text, receivedAt: received, sender: sender),
);

ExtractedTransaction extract(
  String text, {
  CaptureSource source = CaptureSource.sms,
  String? sender = '85540',
  List<ParserTemplate>? templates,
  List<CaptureKeyword> keywords = const [],
}) => switch (read(
  text,
  source: source,
  sender: sender,
  templates: templates,
  keywords: keywords,
)) {
  CaptureExtracted(:final transaction) => transaction,
  CaptureDropped(:final reason) => fail('Se descartó: ${reason.name}\n$text'),
};

DropReason? dropped(
  String text, {
  CaptureSource source = CaptureSource.sms,
  String? sender = '85540',
}) => switch (read(text, source: source, sender: sender)) {
  CaptureDropped(:final reason) => reason,
  CaptureExtracted() => null,
};

void main() {
  group('capa 0: seguridad', () {
    test('códigos, claves y pagos rechazados se descartan', () {
      for (final text in [
        'Tu código de verificación es 483920. No lo compartas.',
        'Bancolombia: tu clave dinámica es 123456',
        r'OTP 998877 para tu compra de $45.900 en RAPPI',
        'Usa la contraseña temporal 1234',
        // Tilde escrita como carácter aparte.
        'Tu código es 1111 por \$20.000',
        'Nunca la compartas: 4455, no la compartas',
        r'Compra por $45.900 en EXITO rechazada por fondos insuficientes',
        r'Tu compra de $10.000 fue DECLINADA',
        r'Intento fallido de compra por $80.000 en AMAZON',
        r'Transacción no exitosa por $50.000 con tu tarjeta *1234',
      ]) {
        for (final source in CaptureSource.values) {
          expect(
            dropped(text, source: source),
            DropReason.sensitive,
            reason: text,
          );
        }
      }
    });

    test('el mensaje original no aparece al imprimir una captura', () {
      final raw = RawCapture(
        source: CaptureSource.sms,
        text: 'secreto 123',
        receivedAt: received,
      );
      expect('$raw', isNot(contains('secreto')));
    });
  });

  group('capa 1: plantillas', () {
    test('compra con tarjeta', () {
      final t = extract(
        r'Banco: Compraste $45.900,00 en RAPPI*REST con tu T.Cred *1234 el '
        '09/12/2026 20:15.',
      );
      expect(t.type, DetectedType.expense);
      expect(t.amount, cop(45900));
      expect(t.merchant, 'RAPPI*REST');
      expect(t.merchantKey, 'rappi');
      expect(t.last4, '1234');
      expect(t.occurredAt, DateTime(2026, 12, 9, 20, 15));
      expect(t.confidence, CaptureConfidence.high);
      expect(t.layer, ExtractionLayer.template);
      expect(t.maskedSnippet, null);
    });

    test('transferencia a otra persona', () {
      final t = extract(
        r'Banco: Transferiste $120.000 desde tu cuenta *5678 a JUAN P el '
        '09/12/2026.',
      );
      expect(t.type, DetectedType.expense);
      expect(t.amount, cop(120000));
      expect(t.merchant, 'JUAN P');
      expect(t.last4, '5678');
      expect(t.occurredAt, received);
      expect(t.confidence, CaptureConfidence.high);
    });

    test('Google Wallet, en una frase o en título y texto', () {
      for (final text in [
        r'Google Wallet: Pagaste $18.500 en TIENDA D1 con Visa ••1234.',
        'TIENDA D1\n\$18.500 con Visa •••• 1234',
        'TIENDA D1\nCOP 18,500.00 with Visa ••1234',
      ]) {
        final t = extract(
          text,
          source: CaptureSource.googleWallet,
          sender: null,
        );
        expect(t.amount, cop(18500), reason: text);
        expect(t.merchant, 'TIENDA D1', reason: text);
        expect(t.last4, '1234', reason: text);
        expect(t.confidence, CaptureConfidence.high, reason: text);
      }
    });

    test('otros formatos de bancos', () {
      var t = extract(
        r'Bancolombia le informa Compra por $62.300,00 en EXITO COLINA 14:05. '
        '09/12/2026 T.Cred *4321.',
      );
      expect(
        (t.amount, t.merchant, t.last4),
        (cop(62300), 'EXITO COLINA', '4321'),
      );
      expect(t.occurredAt, DateTime(2026, 12, 9, 14, 5));

      t = extract(
        r'DAVIVIENDA: Compra aprobada por $30.000 con tarjeta terminada en '
        '9876. Lugar: FARMATODO 12. Fecha 2026/12/09',
      );
      expect(
        (t.amount, t.merchant, t.last4),
        (cop(30000), 'FARMATODO 12', '9876'),
      );

      t = extract(
        r'Recibiste una transferencia por $500.000 de MARIA LOPEZ en tu '
        'cuenta *5678.',
      );
      expect(t.type, DetectedType.income);
      expect(
        (t.amount, t.merchant, t.last4),
        (cop(500000), 'MARIA LOPEZ', '5678'),
      );

      t = extract(r'Nequi: PEDRO PEREZ te envió $20.000, ¡qué bien!');
      expect(t.type, DetectedType.income);
      expect((t.amount, t.merchant), (cop(20000), 'PEDRO PEREZ'));

      t = extract(
        r'Recibiste un pago de nómina de EMPRESA SAS por $3.250.000 en tu '
        'cuenta *5678',
      );
      expect(t.type, DetectedType.income);
      expect((t.amount, t.merchant), (cop(3250000), 'EMPRESA SAS'));
    });

    test('un retiro y el pago de una tarjeta no son gastos', () {
      expect(
        extract(r'Retiraste $300.000 en CAJERO CENTRO con tu T.Deb *1234').type,
        DetectedType.withdrawal,
      );
      for (final text in [
        r'Recibimos tu pago de $850.000 a la tarjeta *1234',
        r'Pagaste $850.000 a tu tarjeta de crédito *1234',
        r'Banco: abono por $850.000 a tu tarjeta *1234 aplicado',
      ]) {
        expect(extract(text).type, DetectedType.cardPayment, reason: text);
      }
      // Pagar CON la tarjeta sí es un gasto.
      expect(
        extract(r'Pagaste $20.000 en ARA con tu tarjeta de crédito *1234').type,
        DetectedType.expense,
      );
    });

    test('nunca queda la cuenta completa de otra persona', () {
      final t = extract(
        r'Transferiste $50.000 desde tu cuenta *5678 a la cuenta '
        '*00012345678901',
      );
      expect(t.last4, '5678');
      expect(t.merchant, null);
      final key = extract(r'Transferiste $50.000 a 3001234567 desde *5678');
      expect(key.merchant ?? '', isNot(contains('3001234567')));
    });

    test('lo enseñado va primero y la versión más nueva gana', () {
      ParserTemplate template(
        String id,
        TemplateOrigin origin, {
        int version = 1,
        String type = 'expense',
      }) => ParserTemplate.fromJson({
        'id': id,
        'issuer': 'Mi banco',
        'type': type,
        'version': version,
        'pattern': 'movimiento {amount} {merchant}{end}',
      }, origin: origin);

      final t = extract(
        r'MiBanco movimiento $9.900 PANADERIA con tarjeta *1111',
        templates: [...base, template('mia', TemplateOrigin.learned)],
      );
      expect(t.layer, ExtractionLayer.learned);
      expect((t.amount, t.merchant, t.last4), (cop(9900), 'PANADERIA', '1111'));

      final merged = TemplateSet.merge([
        template('a', TemplateOrigin.base),
        template('a', TemplateOrigin.remote, version: 2, type: 'income'),
        template('b', TemplateOrigin.learned),
      ]);
      expect([for (final m in merged) '${m.id}${m.version}'], ['b1', 'a2']);
    });

    test('las plantillas inválidas o peligrosas se rechazan', () {
      Map<String, Object?> json(Map<String, Object?> changes) => {
        'id': 'x',
        'issuer': 'X',
        'type': 'expense',
        'version': 1,
        'pattern': 'pago {amount}',
        ...changes,
      };
      ParserTemplate build(Map<String, Object?> changes) =>
          ParserTemplate.fromJson(json(changes), origin: TemplateOrigin.remote);

      expect(build({}).id, 'x');
      expect(build(build({}).toJson()).pattern, 'pago {amount}');
      for (final bad in <Map<String, Object?>>[
        {'pattern': 'pago sin importe'},
        {'pattern': '(a+)+{amount}'},
        {'pattern': '({amount}'},
        {'pattern': 'a' * 601},
        {'type': 'robo'},
        {'id': null},
        {'version': '1'},
        {
          'sources': ['telegrama'],
        },
        {
          'sources': [null],
        },
      ]) {
        expect(() => build(bad), throwsFormatException, reason: '$bad');
      }
      // Una sola mala invalida el archivo entero.
      expect(
        () => TemplateSet.parse(
          jsonEncode({
            'templates': [
              json({}),
              json({'id': 'y', 'pattern': 'nada'}),
            ],
          }),
          origin: TemplateOrigin.remote,
        ),
        throwsFormatException,
      );
    });
  });

  group('capa 2: reglas generales', () {
    test('lee un formato desconocido de un banco', () {
      final t = extract(
        'Cooperativa: cargo a su cuenta *7788 de COP 45,900.00 en DROGUERIA '
        'LA 5 el 9 de diciembre de 2026 8:05 p.m.',
      );
      expect(t.layer, ExtractionLayer.generic);
      expect(t.type, DetectedType.expense);
      expect(
        (t.amount, t.merchant, t.last4),
        (cop(45900), 'DROGUERIA LA 5', '7788'),
      );
      expect(t.occurredAt, DateTime(2026, 12, 9, 20, 5));
      expect(t.confidence, CaptureConfidence.medium);
    });

    test('si no se leyó bien queda en baja, con el fragmento tapado', () {
      final t = extract(
        r'Banco X informa pago por $80.000. Saldo disponible $1.234.567. '
        'Cuenta 12345678901',
      );
      expect(t.confidence, CaptureConfidence.low);
      expect(t.amount, cop(80000));
      expect(t.maskedSnippet, contains(r'$80.000'));
      expect(t.maskedSnippet, isNot(contains('1.234.567')));
      expect(t.maskedSnippet, isNot(contains('12345678901')));
    });

    test('mensajes personales y publicidad no interesan', () {
      expect(
        dropped(
          'Parce, el pago del almuerzo fueron 20.000, me consignas',
          sender: 'Juan',
        ),
        DropReason.notATransaction,
      );
      expect(
        dropped(r'Aprovecha: $50.000 de descuento en tu próxima compra'),
        DropReason.notATransaction,
      );
      expect(dropped('Tu pedido va en camino'), DropReason.notATransaction);
    });

    test('lo pegado a mano siempre se intenta leer', () {
      final t = extract(
        r'almuerzo $18.000 en LA BRASA',
        source: CaptureSource.manual,
        sender: null,
      );
      expect((t.amount, t.merchant), (cop(18000), 'LA BRASA'));
      expect(
        dropped('hola', source: CaptureSource.manual),
        DropReason.notATransaction,
      );
    });

    test(
      'la palabra que dice qué pasó manda sobre la que solo nombra algo',
      () {
        for (final (text, type) in [
          (
            r'Banco: Transferencia recibida por $80.000 de JUAN en tu cuenta *1234',
            DetectedType.income,
          ),
          (
            r'Banco: Pago recibido de ANA por $45.000 en tu cuenta *1234',
            DetectedType.income,
          ),
          (
            r'Banco: Transferencia por $30.000, te enviaron desde otra cuenta *1234',
            DetectedType.income,
          ),
          (
            r'Banco: Pago en cajero. Retiro por $50.000 de tu cuenta *1234',
            DetectedType.withdrawal,
          ),
          (r'Nequi: Sacaste $100.000 en cajero', DetectedType.withdrawal),
          (
            r'Banco: Compra por $12.000 en TIENDA con tu tarjeta *1234',
            DetectedType.expense,
          ),
          (
            r'Banco: Transferencia por $20.000 a JUAN desde tu cuenta *1234',
            DetectedType.expense,
          ),
        ]) {
          expect(
            extract(text, source: CaptureSource.manual, sender: null).type,
            type,
            reason: text,
          );
        }
      },
    );

    test('las palabras clave se pueden agregar y apagar', () {
      const text = r'Banco: giro de $70.000 en tu cuenta *1234';
      expect(dropped(text), DropReason.notATransaction);
      expect(
        extract(
          text,
          keywords: const [CaptureKeyword('Giro', DetectedType.income)],
        ).type,
        DetectedType.income,
      );
      expect(
        CaptureKeyword.merge(const [
          CaptureKeyword('pago', DetectedType.expense, isActive: false),
        ]).map((k) => k.word),
        isNot(contains('pago')),
      );
    });
  });

  group('campos', () {
    test('importes colombianos e internacionales', () {
      for (final (text, expected) in [
        (r'Compra $45.900 en X', cop(45900)),
        (r'Compra $45.900,00 en X', cop(45900)),
        ('Compra COP 45,900.00 en X', cop(45900)),
        (r'Compra $1.250.000 en X', cop(1250000)),
        (r"Compra $1'250.000 en X", cop(1250000)),
        (r'Compra por $ 45900.', cop(45900)),
        ('Compra por 45.900 en X', cop(45900)),
        ('Compra de 45900 pesos', cop(45900)),
        (r'Compra de $12.345,67', const Money(1234567, 'COP')),
        (r'Compra US$ 12.99 en X', const Money(1299, 'USD')),
        ('Compra USD 1,012.99 en X', const Money(101299, 'USD')),
        // El saldo no es lo que se pagó.
        (r'Saldo $900.000. Compra $5.000', cop(5000)),
        (r'Cupo disponible: $900.000 compra por $5.000', cop(5000)),
      ]) {
        expect(
          FieldFinders.amount(text, Currencies.cop),
          expected,
          reason: text,
        );
      }
      for (final text in [
        'tarjeta *1234 el 09/12/2026 20:15',
        r'Compra $0',
        r'Saldo: $900.000',
      ]) {
        expect(FieldFinders.amount(text, Currencies.cop), null, reason: text);
      }
    });

    test('últimos 4 dígitos', () {
      for (final (text, expected) in [
        ('con T.Cred *1234', '1234'),
        ('Visa ••1234', '1234'),
        ('Visa •••• 1234.', '1234'),
        ('tarjeta terminada en 1234', '1234'),
        ('tarjeta XX1234', '1234'),
        ('su cuenta 1234 tuvo', '1234'),
        ('cuenta *00001234', '1234'),
        (r'$1234 sin tarjeta', null),
        ('el 09/12/2026', null),
      ]) {
        expect(FieldFinders.last4(text), expected, reason: text);
      }
    });

    test('la fecha imposible se ignora', () {
      expect(FieldFinders.occurredAt('el 31/02/2026', received), received);
      expect(FieldFinders.occurredAt('el 09/12/2027', received), received);
      expect(FieldFinders.occurredAt('el 09/12/2020', received), received);
      expect(
        FieldFinders.occurredAt('el 08/12/2026', received),
        DateTime(2026, 12, 8, 12),
      );
      expect(
        FieldFinders.occurredAt('08/12/26 8:05 pm', received),
        DateTime(2026, 12, 8, 20, 5),
      );
    });

    test('el fragmento tapado no deja números largos, saldos ni enlaces', () {
      final masked = CaptureText.mask(
        r'Pago $45.900 el 09/12/2026 20:15 cta 12345678901 tel 300 123 4567 '
        r'saldo $1.000.000 https://banco.co/x correo a@b.co',
      );
      expect(masked, contains(r'$45.900'));
      expect(masked, contains('09/12/2026 20:15'));
      for (final hidden in ['12345678901', '4567', '1.000.000', 'http', '@']) {
        expect(masked, isNot(contains(hidden)), reason: hidden);
      }
      expect(CaptureText.mask('x' * 500).length, CaptureText.maxSnippet);
    });
  });

  group('nombres de comercios', () {
    test('se reducen a lo que los distingue', () {
      for (final (raw, expected) in [
        ('RAPPI*REST 123', 'rappi'),
        ('Rappi', 'rappi'),
        ('UBER *TRIP', 'uber'),
        ('PAYU*NETFLIX', 'netflix'),
        ('NETFLIX.COM', 'netflix'),
        ('Almacenes Éxito S.A.', 'almacenes exito'),
        ('INVERSIONES PEPE S.A.S', 'inversiones pepe'),
        ('OLIMPICA SUC 045', 'olimpica'),
        ('TIENDA D1', 'tienda d1'),
        ('7 11', '7 11'),
      ]) {
        expect(MerchantNames.normalize(raw), expected, reason: raw);
      }
    });

    test('reconoce el mismo comercio y separa los distintos', () {
      bool same(String a, String b) => MerchantNames.areSame(
        MerchantNames.normalize(a),
        MerchantNames.normalize(b),
      );
      expect(same('RAPPI*REST 123', 'Rappi'), isTrue);
      expect(same('NETFLIX.COM', 'Netflix'), isTrue);
      expect(same('MERCADOLIBRE', 'Mercado Libre'), isTrue);
      expect(same('TIENDA D1', 'D1'), isTrue);
      expect(same('SPOTIFYCO', 'Spotify'), isTrue);
      expect(same('Uber', 'DiDi'), isFalse);
      expect(same('Netflix', 'Spotify'), isFalse);
      expect(same('', 'Spotify'), isFalse);
    });
  });

  test('la huella de un mismo pago es igual desde SMS y Google Wallet', () {
    final sms = extract(r'Compraste $18.500 en TIENDA D1 con tu T.Cred *1234');
    final wallet = extract(
      'TIENDA D1\n\$18.500 con Visa ••1234',
      source: CaptureSource.googleWallet,
    );
    expect(sms.fingerprint, wallet.fingerprint);
    expect(sms.fingerprint, 'out|1850000COP|1234|tienda d1');
  });

  test('un mensaje larguísimo no traba el lector', () {
    final watch = Stopwatch()..start();
    read('Compraste \$45.900 en ${'a b ' * 5000}');
    read('compra ${'por ' * 5000} \$1');
    read('* ' * 5000);
    read('1 ' * 5000);
    expect(watch.elapsedMilliseconds, lessThan(1000));
  });
}

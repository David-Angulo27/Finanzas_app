import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_pipeline.dart';
import 'package:finanzas_app/domain/capture/capture_text.dart';
import 'package:finanzas_app/domain/capture/parser_template.dart';
import 'package:finanzas_app/domain/capture/template_teacher.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:flutter_test/flutter_test.dart';

/// Mensajes inventados: nunca poner aquí uno real sin cambiarle los datos.
Money cop(int major) => Money.major(major, 'COP');

/// Lo que se toca en el mensaje: las palabras que ocupan [value].
TextPick pick(String text, String value) {
  final start = text.indexOf(value);
  expect(start, isNonNegative, reason: value);
  final end = start + value.length;
  final words = TemplateTeacher.words(text)
      .where((w) => w.end > start && w.start < end);
  return (start: words.first.start, end: words.last.end);
}

TaughtFormat teach(
  String text, {
  String? amount,
  String? merchant,
  String? last4,
  String issuer = 'Banco Azul',
  DetectedType type = DetectedType.expense,
  Set<CaptureSource> sources = const {},
}) => TemplateTeacher.teach(
  id: 'propia-1',
  text: text,
  issuer: issuer,
  type: type,
  sources: sources,
  picks: {
    if (amount != null) TaughtField.amount: pick(text, amount),
    if (merchant != null) TaughtField.merchant: pick(text, merchant),
    if (last4 != null) TaughtField.last4: pick(text, last4),
  },
);

ExtractedTransaction? next(
  TaughtFormat format,
  String text, {
  CaptureSource source = CaptureSource.sms,
}) => switch (CapturePipeline(templates: [format.template]).read(
  RawCapture(
    source: source,
    text: text,
    receivedAt: DateTime(2026, 12, 9, 20, 16),
    sender: '85540',
  ),
)) {
  CaptureExtracted(:final transaction) => transaction,
  CaptureDropped() => null,
};

void main() {
  const first =
      r'Banco Azul informa: movimiento por $45.900 hecho en RAPPI SAS. '
      'Producto *5678 09/12/2026';
  const second =
      r'Banco Azul informa: movimiento por $1.250.000 hecho en TIENDA DEL SOL. '
      'Producto *4321 10/12/2026';

  test('lo enseñado con un mensaje lee el siguiente, con confianza alta', () {
    final format = teach(
      first,
      amount: r'$45.900',
      merchant: 'RAPPI SAS.',
      last4: '*5678',
    );
    expect(format.amount, cop(45900));
    expect(format.merchant, 'RAPPI SAS');
    expect(format.last4, '5678');
    expect(format.template.origin, TemplateOrigin.learned);

    final t = next(format, second)!;
    expect(t.amount, cop(1250000));
    expect(t.merchant, 'TIENDA DEL SOL');
    expect(t.last4, '4321');
    expect(t.layer, ExtractionLayer.learned);
    expect(t.confidence, CaptureConfidence.high);
    expect(t.maskedSnippet, isNull);
  });

  test('también desde el fragmento tapado que quedó en la bandeja', () {
    const raw =
        'Banco Azul informa:\n'
        r'movimiento por $45.900 hecho en RAPPI SAS. Cuenta 12345678. '
        r'Saldo $2.000.000';
    final snippet = CaptureText.mask(CaptureText.clean(raw));
    expect(snippet, contains('••••••••'));
    expect(snippet, isNot(contains('2.000.000')));
    final format = teach(snippet, amount: r'$45.900', merchant: 'RAPPI SAS.');
    final t = next(
      format,
      'Banco Azul informa:\n'
      r'movimiento por $9.900 hecho en D1. Cuenta 87654321. Saldo $1.990.100',
    )!;
    expect(t.amount, cop(9900));
    expect(t.merchant, 'D1');
  });

  test('si el valor quedó tapado se aprende dónde va, sin inventarlo', () {
    const snippet = 'Banco Azul informa cargo valor ••.••• en RAPPI';
    final format = teach(snippet, amount: '••.•••', merchant: 'RAPPI');
    expect(format.amount, isNull);
    expect(format.merchant, 'RAPPI');
    final t = next(format, 'Banco Azul informa cargo valor 18.500 en D1')!;
    expect(t.amount, cop(18500));
    expect(t.merchant, 'D1');
  });

  test('comercio primero, y un número suyo no es el valor', () {
    const text = r'TIENDA 24 $18.500 aprobado Banco Azul';
    final format = teach(text, amount: r'$18.500', merchant: 'TIENDA 24');
    expect(
      next(format, r'CINE 80 $32.000 aprobado Banco Azul')!.amount,
      cop(32000),
    );
  });

  test('no lee los mensajes de otro banco', () {
    final format = teach(first, amount: r'$45.900', merchant: 'RAPPI SAS.');
    expect(
      next(
        format,
        r'Banco Rojo informa: movimiento por $9.000 hecho en D1. Producto',
      )?.layer,
      isNot(ExtractionLayer.learned),
    );
    expect(next(format, 'Banco Azul te desea feliz navidad'), isNull);
  });

  test('solo vale para la fuente de donde salió', () {
    final format = teach(
      first,
      amount: r'$45.900',
      sources: {CaptureSource.googleWallet},
    );
    expect(
      next(format, second, source: CaptureSource.googleWallet)?.layer,
      ExtractionLayer.learned,
    );
    expect(next(format, second)?.layer, isNot(ExtractionLayer.learned));
  });

  test('la plantilla no guarda el mensaje ni lo que se señaló', () {
    final json = teach(
      'Hola PEDRO PEREZ, tu clave de cliente 99887766 sigue activa. $first',
      amount: r'$45.900',
      merchant: 'RAPPI SAS.',
      last4: '*5678',
    ).template.toJson().toString();
    for (final secret in ['45.900', 'RAPPI', '5678', '99887766', 'PEDRO']) {
      expect(json, isNot(contains(secret)));
    }
  });

  test('lo aprendido no se salta la seguridad', () {
    final format = teach(first, amount: r'$45.900');
    expect(next(format, '$second. Su clave es 483920'), isNull);
    // Un consejo no es un código.
    expect(next(format, '$second. No comparta su clave'), isNotNull);
  });

  test('explica qué falta', () {
    void fails(TaughtFormat Function() action, String message) => expect(
      action,
      throwsA(
        isA<DomainException>().having(
          (e) => e.message,
          'mensaje',
          contains(message),
        ),
      ),
    );
    fails(() => teach(first, merchant: 'RAPPI'), 'el valor');
    fails(() => teach(first, amount: 'movimiento'), 'un número');
    fails(() => teach(first, amount: r'$45.900', last4: 'RAPPI'), '4 números');
    fails(
      () => teach(first, amount: r'$45.900', merchant: r'$45.900'),
      'comercio',
    );
    fails(() => teach(first, amount: r'$45.900', issuer: ' '), 'qué banco');
    fails(
      () => teach(r'D1 $5.000', amount: r'$5.000', merchant: 'D1'),
      'muy pocas palabras',
    );
  });
}

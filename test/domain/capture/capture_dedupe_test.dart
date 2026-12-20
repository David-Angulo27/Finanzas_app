import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_dedupe.dart';
import 'package:finanzas_app/domain/capture/capture_pipeline.dart';
import 'package:finanzas_app/domain/capture/merchant_names.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

final at = DateTime(2026, 12, 9, 20, 15);

Money cop(int major) => Money.major(major, 'COP');

String? keyOf(String? merchant) =>
    merchant == null ? null : MerchantNames.normalize(merchant);

ExtractedTransaction incoming({
  CaptureSource source = CaptureSource.googleWallet,
  int? amount = 45900,
  String? merchant = 'Rappi',
  String? last4 = '1234',
  DetectedType type = DetectedType.expense,
  int minutes = 1,
  DateTime? alsoReceivedAt,
}) => ExtractedTransaction(
  source: source,
  type: type,
  amount: amount == null ? null : cop(amount),
  merchant: merchant,
  merchantKey: keyOf(merchant),
  last4: last4,
  occurredAt: at.add(Duration(minutes: minutes)),
  receivedAt: at.add(Duration(minutes: minutes)),
  alsoReceivedAt: alsoReceivedAt,
  confidence: CaptureConfidence.high,
  layer: ExtractionLayer.template,
  fingerprint: CapturePipeline.fingerprintOf(
    type: type,
    amount: amount == null ? null : cop(amount),
    last4: last4,
    merchantKey: keyOf(merchant),
  ),
);

DetectedTransaction known({
  String id = 'k',
  Set<CaptureSource> sources = const {CaptureSource.sms},
  int? amount = 45900,
  String? merchant = 'RAPPI*REST',
  String? last4 = '1234',
  DetectedType type = DetectedType.expense,
  bool dismissed = false,
  int minutes = 0,
}) => DetectedTransaction(
  id: id,
  sources: sources,
  type: type,
  amount: amount == null ? null : cop(amount),
  currencyCode: 'COP',
  merchant: merchant,
  merchantKey: keyOf(merchant),
  last4: last4,
  occurredAt: at.add(Duration(minutes: minutes)),
  receivedAt: at.add(Duration(minutes: minutes)),
  confidence: CaptureConfidence.high,
  layer: ExtractionLayer.template,
  status: DetectedStatus.pending,
  duplicateDismissed: dismissed,
  fingerprint: CapturePipeline.fingerprintOf(
    type: type,
    amount: amount == null ? null : cop(amount),
    last4: last4,
    merchantKey: keyOf(merchant),
  ),
);

TransactionView recorded({
  int amount = 45900,
  String? description = 'Rappi',
  int day = 9,
  String accountId = 'card',
  TransactionType type = TransactionType.expense,
}) => TransactionView(
  id: 'r',
  type: type,
  date: LocalDate(2026, 12, day),
  description: description,
  lines: [
    TransactionLine(
      accountId: accountId,
      accountName: accountId,
      amount: type == TransactionType.income ? cop(amount) : cop(-amount),
    ),
  ],
);

void main() {
  group('el mismo pago por dos fuentes', () {
    String? match(ExtractedTransaction e, DetectedTransaction k) =>
        CaptureDedupe.sameAs(e, [k])?.id;

    test('SMS y Wallet del mismo pago se reconocen', () {
      expect(match(incoming(), known()), 'k');
      expect(match(incoming(minutes: -9), known()), 'k');
      // Uno de los dos no trae el comercio o los dígitos.
      expect(match(incoming(last4: null), known()), 'k');
      expect(match(incoming(), known(merchant: null)), 'k');
    });

    test('si algo se contradice, son dos pagos', () {
      expect(match(incoming(amount: 45901), known()), null);
      expect(match(incoming(last4: '9999'), known()), null);
      expect(match(incoming(type: DetectedType.income), known()), null);
      expect(match(incoming(minutes: 10), known()), null);
      // Sin los 4 dígitos de los dos, el comercio es lo que los distingue.
      expect(match(incoming(merchant: 'Uber', last4: null), known()), null);
      expect(match(incoming(amount: null), known(amount: null)), null);
    });

    test('con los mismos 4 dígitos, el comercio puede llamarse distinto', () {
      expect(match(incoming(merchant: 'INVERSIONES PEPE SAS'), known()), 'k');
      // Pero si hay de dónde escoger, el del mismo comercio.
      final found = CaptureDedupe.sameAs(incoming(minutes: 5), [
        known(id: 'uber', merchant: 'Uber', minutes: 5),
        known(id: 'rappi', minutes: 1),
      ]);
      expect(found?.id, 'rappi');
    });

    test('dos compras iguales y seguidas de la misma fuente no se unen', () {
      for (final source in CaptureSource.values) {
        for (final minutes in [1, 3, 9]) {
          expect(
            match(
              incoming(source: source, minutes: minutes),
              known(merchant: 'Rappi', sources: {source}),
            ),
            null,
            reason: '${source.name}, $minutes min',
          );
        }
      }
    });

    test('al importar, cada mensaje es de un solo movimiento', () {
      final k = known(merchant: 'Rappi');
      final first = incoming(
        source: CaptureSource.sms,
        minutes: 0,
        alsoReceivedAt: at,
      );
      expect(CaptureDedupe.sameAs(first, [k])?.id, 'k');
      // La segunda compra, un minuto después, no se puede quedar con el mismo.
      final second = incoming(
        source: CaptureSource.sms,
        alsoReceivedAt: at.add(const Duration(minutes: 1)),
      );
      expect(CaptureDedupe.sameAs(second, [k], matched: {'k'}), null);
    });

    test('la misma fuente: dos avisos son dos pagos', () {
      final second = incoming(source: CaptureSource.sms, minutes: 3);
      expect(match(second, known(merchant: 'Rappi')), null);
      // Un pago que ya se reconoció por las dos fuentes.
      final both = known(
        sources: {CaptureSource.sms, CaptureSource.googleWallet},
      );
      expect(match(second, both), null);
    });

    test('el mismo mensaje dos veces es uno solo', () {
      final again = incoming(source: CaptureSource.sms, minutes: 0);
      expect(match(again, known(merchant: 'Rappi')), 'k');
      final pasted = incoming(source: CaptureSource.manual, minutes: 0);
      expect(
        match(
          pasted,
          known(merchant: 'Rappi', sources: {CaptureSource.manual}),
        ),
        'k',
      );
    });

    test('entre varios, el más cercano en el tiempo', () {
      final found = CaptureDedupe.sameAs(incoming(minutes: 5), [
        known(id: 'lejos', minutes: -3),
        known(id: 'cerca', minutes: 4),
      ]);
      expect(found?.id, 'cerca');
    });
  });

  group('contra lo registrado a mano', () {
    bool repeated(
      TransactionView r, {
      DetectedTransaction? t,
      Set<String> detected = const {},
    }) =>
        CaptureDedupe.alreadyRecorded(
          t ?? known(),
          [r],
          alreadyDetected: detected,
          accountId: 'card',
        ) !=
        null;

    test('mismo importe y comercio, hasta dos días', () {
      expect(repeated(recorded()), isTrue);
      expect(repeated(recorded(day: 7)), isTrue);
      expect(repeated(recorded(day: 11)), isTrue);
      expect(repeated(recorded(day: 6)), isFalse);
      expect(repeated(recorded(amount: 46000)), isTrue, reason: 'casi igual');
      expect(repeated(recorded(amount: 60000)), isFalse);
    });

    test('mismo importe con otro nombre: solo si es la misma cuenta', () {
      expect(repeated(recorded(description: 'Almuerzo')), isTrue);
      expect(repeated(recorded(description: null, accountId: 'x')), isTrue);
      expect(
        repeated(recorded(description: 'Almuerzo', accountId: 'x')),
        isFalse,
      );
      expect(
        repeated(recorded(description: 'Almuerzo', amount: 46000)),
        isFalse,
      );
    });

    test('no compara un gasto con un ingreso ni con lo ya detectado', () {
      expect(repeated(recorded(type: TransactionType.income)), isFalse);
      expect(repeated(recorded(), detected: {'r'}), isFalse);
      expect(repeated(recorded(), t: known(dismissed: true)), isFalse);
      expect(repeated(recorded(), t: known(amount: null)), isFalse);
    });
  });
}

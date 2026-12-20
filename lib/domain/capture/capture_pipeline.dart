import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import 'bank_signal.dart';
import 'capture.dart';
import 'capture_text.dart';
import 'device_ai.dart';
import 'field_finders.dart';
import 'generic_extractor.dart';
import 'merchant_names.dart';
import 'parser_template.dart';
import 'security_filter.dart';

sealed class CaptureOutcome {
  const CaptureOutcome();
}

/// No deja rastro: no se guarda nada del mensaje.
final class CaptureDropped extends CaptureOutcome {
  const CaptureDropped(this.reason);

  final DropReason reason;
}

enum DropReason {
  /// Trae un código, pide una verificación o es un pago rechazado (capa 0).
  sensitive,

  /// No habla de un movimiento de dinero.
  notATransaction,
}

final class CaptureExtracted extends CaptureOutcome {
  const CaptureExtracted(this.transaction);

  final ExtractedTransaction transaction;
}

/// Lee un mensaje por capas y se queda con la primera que lo entiende:
/// 0) seguridad y que lo escriba un banco, 1) plantillas, 2) reglas generales.
///
/// [read] es la única entrada y solo usa Dart: recibe el texto y, si se sabe,
/// el remitente. Sirve igual en Android, en iPhone o con un texto pegado.
final class CapturePipeline {
  CapturePipeline({
    required Iterable<ParserTemplate> templates,
    Iterable<CaptureKeyword> keywords = const [],
    this.mainCurrency = Currencies.cop,
  }) : templates = TemplateSet.merge(templates),
       keywords = CaptureKeyword.merge(keywords);

  final List<ParserTemplate> templates;
  final List<CaptureKeyword> keywords;

  /// Moneda de los importes que no dicen cuál es.
  final Currency mainCurrency;

  CaptureOutcome read(RawCapture raw) {
    final text = CaptureText.clean(raw.text);
    if (SecurityFilter.isSensitive(text)) {
      return const CaptureDropped(DropReason.sensitive);
    }
    if (!BankSignal.isFromBank(raw, CaptureText.fold(text))) {
      return const CaptureDropped(DropReason.notATransaction);
    }
    return _fromTemplates(raw, text) ??
        _fromRules(raw, text) ??
        const CaptureDropped(DropReason.notATransaction);
  }

  /// Suma lo que leyó la IA del teléfono (capa 3) a lo que ya se sabía de
  /// [raw]: lo leído por reglas manda, menos el tipo.
  ExtractedTransaction withAi(
    RawCapture raw,
    AiReading ai, {
    ExtractedTransaction? known,
  }) {
    final amount = known?.amount ?? ai.amount;
    final merchant = known?.merchant ?? ai.merchant;
    return _build(
      raw,
      CaptureText.clean(raw.text),
      type: ai.type,
      amount: amount,
      merchant: merchant,
      last4: known?.last4 ?? ai.last4,
      layer: ExtractionLayer.deviceAi,
      // Nunca alta: la IA se puede equivocar.
      confidence: amount != null && merchant != null
          ? CaptureConfidence.medium
          : CaptureConfidence.low,
    ).transaction;
  }

  CaptureOutcome? _fromTemplates(RawCapture raw, String text) {
    for (final t in templates) {
      final m = t.read(raw, text, mainCurrency);
      if (m == null || m.amount == null) continue;
      final last4 = m.last4 ?? FieldFinders.last4(text);
      final complete =
          m.merchant != null &&
          (last4 != null || raw.source == CaptureSource.googleWallet);
      return _build(
        raw,
        text,
        type: t.type,
        amount: m.amount,
        merchant: m.merchant,
        last4: last4,
        layer: t.origin == TemplateOrigin.learned
            ? ExtractionLayer.learned
            : ExtractionLayer.template,
        templateId: t.id,
        confidence: complete
            ? CaptureConfidence.high
            : m.merchant != null || last4 != null
            ? CaptureConfidence.medium
            : CaptureConfidence.low,
      );
    }
    return null;
  }

  CaptureOutcome? _fromRules(RawCapture raw, String text) {
    final m = GenericExtractor.read(raw, text, mainCurrency, keywords);
    if (m == null) return null;
    return _build(
      raw,
      text,
      type: m.type,
      amount: m.amount,
      merchant: m.merchant,
      last4: m.last4,
      layer: ExtractionLayer.generic,
      confidence: m.amount != null && m.merchant != null
          ? CaptureConfidence.medium
          : CaptureConfidence.low,
    );
  }

  CaptureExtracted _build(
    RawCapture raw,
    String text, {
    required DetectedType type,
    required Money? amount,
    required String? merchant,
    required String? last4,
    required ExtractionLayer layer,
    required CaptureConfidence confidence,
    String? templateId,
  }) {
    final key = merchant == null ? null : MerchantNames.normalize(merchant);
    return CaptureExtracted(
      ExtractedTransaction(
        source: raw.source,
        type: type,
        amount: amount,
        merchant: merchant,
        merchantKey: key == null || key.isEmpty ? null : key,
        last4: last4,
        occurredAt: FieldFinders.occurredAt(text, raw.receivedAt),
        receivedAt: raw.receivedAt,
        alsoReceivedAt: raw.alsoReceivedAt,
        confidence: confidence,
        layer: layer,
        templateId: templateId,
        fingerprint: fingerprintOf(
          type: type,
          amount: amount,
          last4: last4,
          merchantKey: key,
        ),
        // Solo se guarda un pedazo, ya tapado, si hará falta para enseñarle
        // el formato a la app.
        maskedSnippet: confidence == CaptureConfidence.low
            ? CaptureText.mask(text)
            : null,
      ),
    );
  }

  /// Huella de un pago. La ventana de tiempo se compara aparte.
  static String fingerprintOf({
    required DetectedType type,
    required Money? amount,
    required String? last4,
    required String? merchantKey,
  }) => [
    type == DetectedType.income ? 'in' : 'out',
    amount == null ? '' : '${amount.minor}${amount.currencyCode}',
    last4 ?? '',
    merchantKey ?? '',
  ].join('|');
}

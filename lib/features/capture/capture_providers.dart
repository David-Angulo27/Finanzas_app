import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/di.dart';
import '../../core/money/currency.dart';
import '../../domain/accounts/account.dart';
import '../../domain/capture/capture.dart';
import '../../domain/capture/capture_pipeline.dart';
import '../../domain/capture/capture_settings.dart';
import '../../domain/capture/capture_suggester.dart';
import '../../domain/capture/merchant_catalog.dart';
import '../../domain/capture/parser_template.dart';

/// Lector de mensajes, con las plantillas de la app.
final capturePipelineProvider = FutureProvider<CapturePipeline>((ref) async {
  final json = await rootBundle.loadString(
    'assets/capture/plantillas.json',
    cache: false,
  );
  final currency = ref.watch(
    profileProvider.select((p) => p.value?.mainCurrencyCode),
  );
  return CapturePipeline(
    templates: TemplateSet.parse(json, origin: TemplateOrigin.base),
    mainCurrency: currency == null
        ? Currencies.cop
        : Currencies.byCode(currency),
  );
});

final capturePreferencesProvider = StreamProvider<CapturePreferences>(
  (ref) => ref.watch(captureSettingsRepositoryProvider).watchPreferences(),
);

final merchantRulesProvider = StreamProvider<List<MerchantRule>>(
  (ref) => ref.watch(captureSettingsRepositoryProvider).watchMerchantRules(),
);

final _pendingProvider = StreamProvider<List<DetectedTransaction>>(
  (ref) => ref.watch(detectedRepositoryProvider).watchPending(),
);

final discardedCapturesProvider = StreamProvider<List<DetectedTransaction>>(
  (ref) => ref.watch(detectedRepositoryProvider).watchDiscarded(),
);

/// Un pendiente de la bandeja con lo que la app sugiere para él.
final class InboxItem {
  const InboxItem(this.transaction, this.suggestion);

  final DetectedTransaction transaction;
  final CaptureSuggestion suggestion;

  /// Se puede confirmar sin abrirlo, junto con otros.
  bool get isSure =>
      transaction.confidence == CaptureConfidence.high &&
      suggestion.draft != null;
}

/// Bandeja "Movimientos detectados".
final captureInboxProvider = Provider<List<InboxItem>>((ref) {
  final pending = ref.watch(_pendingProvider).value ?? const [];
  if (pending.isEmpty) return const [];
  final accounts = [
    for (final b
        in ref.watch(accountBalancesProvider).value ?? const <AccountBalance>[])
      b.account,
  ];
  final cards = ref.watch(debitCardsProvider).value ?? const [];
  final categories = ref.watch(categoriesProvider).value ?? const [];
  final rules = ref.watch(merchantRulesProvider).value ?? const [];
  return [
    for (final t in pending)
      InboxItem(
        t,
        CaptureSuggester.suggest(
          t,
          accounts: accounts,
          debitCards: cards,
          categories: categories,
          rules: rules,
        ),
      ),
  ];
});

/// Recibe mensajes de cualquier fuente y los deja en la bandeja.
final captureIntakeProvider = Provider<CaptureIntake>(CaptureIntake.new);

final class CaptureIntake {
  const CaptureIntake(this._ref);

  final Ref _ref;

  /// Lee [text] y, si es un movimiento, lo deja en la bandeja. El texto no se
  /// guarda. Devuelve por qué se descartó, o `null` si quedó en la bandeja.
  Future<DropReason?> paste(String text) => _receive(
    RawCapture(
      source: CaptureSource.manual,
      text: text,
      receivedAt: _ref.read(clockProvider).now(),
    ),
  );

  Future<DropReason?> _receive(RawCapture raw) async {
    final pipeline = await _ref.read(capturePipelineProvider.future);
    switch (pipeline.read(raw)) {
      case CaptureDropped(:final reason):
        return reason;
      case CaptureExtracted(:final transaction):
        await _ref.read(detectedRepositoryProvider).add(transaction);
        return null;
    }
  }
}

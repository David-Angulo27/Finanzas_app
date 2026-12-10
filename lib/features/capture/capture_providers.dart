import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/di.dart';
import '../../core/money/currency.dart';
import '../../data/io/capture_bridge.dart';
import '../../domain/accounts/account.dart';
import '../../domain/capture/capture.dart';
import '../../domain/capture/capture_dedupe.dart';
import '../../domain/capture/capture_pipeline.dart';
import '../../domain/capture/capture_settings.dart';
import '../../domain/capture/capture_suggester.dart';
import '../../domain/capture/merchant_catalog.dart';
import '../../domain/capture/parser_template.dart';
import '../../domain/capture/recurring_matcher.dart';
import '../../domain/ledger/transaction.dart';

/// Lector de mensajes, con las plantillas de la app.
final capturePipelineProvider = FutureProvider<CapturePipeline>((ref) async {
  final json = await rootBundle.loadString(
    'assets/capture/plantillas.json',
    cache: false,
  );
  final currency =
      ref.watch(profileProvider.select((p) => p.value?.mainCurrencyCode)) ??
      (await ref.read(profileRepositoryProvider).get()).mainCurrencyCode;
  return CapturePipeline(
    templates: TemplateSet.parse(json, origin: TemplateOrigin.base),
    mainCurrency: Currencies.byCode(currency),
  );
});

final capturePreferencesProvider = StreamProvider<CapturePreferences>(
  (ref) => ref.watch(captureSettingsRepositoryProvider).watchPreferences(),
);

final merchantRulesProvider = StreamProvider<List<MerchantRule>>(
  (ref) => ref.watch(captureSettingsRepositoryProvider).watchMerchantRules(),
);

/// Otros nombres con los que llega el cobro de cada recurrente.
final recurringAliasesProvider = StreamProvider<Map<String, Set<String>>>(
  (ref) => ref.watch(captureSettingsRepositoryProvider).watchRecurringAliases(),
);

final _pendingProvider = StreamProvider<List<DetectedTransaction>>(
  (ref) => ref.watch(detectedRepositoryProvider).watchPending(),
);

final discardedCapturesProvider = StreamProvider<List<DetectedTransaction>>(
  (ref) => ref.watch(detectedRepositoryProvider).watchDiscarded(),
);

final _recordedIdsProvider = StreamProvider<Set<String>>(
  (ref) => ref.watch(detectedRepositoryProvider).watchRecordedIds(),
);

/// ¿Hay acceso a las notificaciones? Se vuelve a mirar al volver a la app:
/// el usuario lo puede quitar en los ajustes del teléfono.
final capturePermissionProvider = FutureProvider<bool>(
  (ref) => ref.watch(captureBridgeProvider).isAllowed(),
);

/// ¿Esta compilación puede leer SMS directamente?
final canReadSmsProvider = FutureProvider<bool>(
  (ref) => ref.watch(captureBridgeProvider).canReadSms(),
);

/// Mantiene al teléfono escuchando lo que el usuario eligió y lleva a la
/// bandeja lo que llega con la app abierta.
final captureSyncProvider = Provider<void>((ref) {
  final bridge = ref.watch(captureBridgeProvider);
  if (!bridge.isSupported) return;
  final intake = ref.watch(captureIntakeProvider);
  Future<void> guarded(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      debugPrint('Captura automática: ${e.runtimeType}');
    }
  }

  final signals = bridge.signals.listen(
    (signal) => switch (signal) {
      CaptureSignal.captured => unawaited(
        guarded(() => intake.receiveFrom(bridge)),
      ),
      CaptureSignal.changed => ref.read(detectedRepositoryProvider).refresh(),
    },
  );
  ref
    ..onDispose(() => unawaited(signals.cancel()))
    ..listen(capturePreferencesProvider, (_, next) {
      final prefs = next.value;
      if (prefs == null) return;
      unawaited(
        guarded(
          () => bridge.listen(
            wallet: prefs.listenedWallet,
            sms: prefs.listenedSms,
            directSms: prefs.readsSms,
          ),
        ),
      );
    }, fireImmediately: true);
  // Lo que llegó mientras la app abría.
  unawaited(guarded(() => intake.receiveFrom(bridge)));
});

/// Un pendiente de la bandeja con lo que la app sugiere para él.
final class InboxItem {
  const InboxItem(
    this.transaction,
    this.suggestion, {
    this.duplicate,
    this.paid,
    this.matches = const [],
  });

  final DetectedTransaction transaction;
  final CaptureSuggestion suggestion;

  /// Lo que el usuario ya registró a mano y parece ser lo mismo.
  final TransactionView? duplicate;

  /// El recurrente que parece ser, si el de ese periodo ya se registró.
  final RecurringMatch? paid;

  /// Los recurrentes por pagar que podría ser, del más parecido al menos.
  final List<RecurringMatch> matches;

  /// Antes de confirmarlo hay que decir si es lo mismo que algo que ya está.
  bool get hasQuestion =>
      duplicate != null || paid != null || matches.isNotEmpty;

  /// Se puede confirmar sin abrirlo, junto con otros.
  bool get isSure =>
      transaction.confidence == CaptureConfidence.high &&
      !hasQuestion &&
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
  final recorded = ref.watch(transactionsProvider).value ?? const [];
  final detected = ref.watch(_recordedIdsProvider).value ?? const {};
  final recurring = ref.watch(recurringRulesProvider).value ?? const [];
  final aliases = ref.watch(recurringAliasesProvider).value ?? const {};
  final tolerance = ref.watch(
    capturePreferencesProvider.select((p) => p.value?.tolerance),
  );

  InboxItem item(DetectedTransaction t, CaptureSuggestion suggestion) {
    final found = RecurringMatcher.find(
      t,
      rules: recurring,
      aliases: aliases,
      transactions: recorded,
      tolerance: tolerance ?? const RecurringTolerance(),
      accountId: suggestion.account?.id,
    );
    if (found.firstOrNull case final best? when best.isPaid) {
      return InboxItem(t, suggestion, paid: best);
    }
    return InboxItem(
      t,
      suggestion,
      duplicate: CaptureDedupe.alreadyRecorded(
        t,
        recorded,
        alreadyDetected: detected,
        accountId: suggestion.account?.id,
      ),
      matches: [
        for (final m in found)
          if (!m.isPaid) m,
      ],
    );
  }

  return [
    for (final t in pending)
      item(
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

/// Qué pasó con un mensaje.
enum CaptureResult { added, alreadyThere, sensitive, notATransaction }

/// Recibe mensajes de cualquier fuente y los deja en la bandeja.
final captureIntakeProvider = Provider<CaptureIntake>(CaptureIntake.new);

final class CaptureIntake {
  const CaptureIntake(this._ref);

  final Ref _ref;

  /// Lee [text] y, si es un movimiento, lo deja en la bandeja. El texto no se
  /// guarda.
  Future<CaptureResult> paste(String text) => _receive(
    RawCapture(
      source: CaptureSource.manual,
      text: text,
      receivedAt: _ref.read(clockProvider).now(),
    ),
  );

  /// Lee todo lo que espera en [source], si el usuario tiene encendida la
  /// captura. Un mensaje que falle no detiene a los demás.
  Future<void> receiveFrom(TransactionSource source) async {
    final prefs = await _ref
        .read(captureSettingsRepositoryProvider)
        .watchPreferences()
        .first;
    for (;;) {
      final batch = await source.take();
      if (batch.isEmpty) return;
      for (final raw in batch) {
        if (!prefs.accepts(raw.source)) continue;
        try {
          await _receive(raw);
        } on Object catch (e) {
          // Solo el tipo: el mensaje del error podría traer datos.
          debugPrint('No se pudo leer un mensaje: ${e.runtimeType}');
        }
      }
    }
  }

  Future<CaptureResult> _receive(RawCapture raw) async {
    final pipeline = await _ref.read(capturePipelineProvider.future);
    switch (pipeline.read(raw)) {
      case CaptureDropped(reason: DropReason.sensitive):
        return CaptureResult.sensitive;
      case CaptureDropped(reason: DropReason.notATransaction):
        return CaptureResult.notATransaction;
      case CaptureExtracted(:final transaction):
        final added = await _ref
            .read(detectedRepositoryProvider)
            .add(transaction);
        return added.isNew ? CaptureResult.added : CaptureResult.alreadyThere;
    }
  }
}

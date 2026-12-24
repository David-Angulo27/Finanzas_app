import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/di.dart';
import '../../core/money/currency.dart';
import '../../data/io/capture_bridge.dart';
import '../../domain/accounts/account.dart';
import '../../domain/capture/capture.dart';
import '../../domain/capture/capture_inbox.dart';
import '../../domain/capture/capture_pipeline.dart';
import '../../domain/capture/capture_settings.dart';
import '../../domain/capture/generic_extractor.dart';
import '../../domain/capture/merchant_catalog.dart';
import '../../domain/capture/parser_template.dart';
import '../../domain/capture/recurring_matcher.dart';
import 'capture_ai.dart';
import 'capture_notifier.dart';

/// Los formatos de mensaje que vienen con la app.
final captureTemplatesProvider = FutureProvider<List<ParserTemplate>>(
  (ref) async => TemplateSet.parse(
    await rootBundle.loadString('assets/capture/plantillas.json', cache: false),
    origin: TemplateOrigin.base,
  ),
);

/// Los que el usuario enseñó y los descargados.
final savedTemplatesProvider = StreamProvider<List<ParserTemplate>>(
  (ref) => ref.watch(captureSettingsRepositoryProvider).watchTemplates(),
);

final capturePreferencesProvider = StreamProvider<CapturePreferences>(
  (ref) => ref.watch(captureSettingsRepositoryProvider).watchPreferences(),
);

/// Las palabras clave del usuario (las de la app van en el lector).
final captureKeywordsProvider = StreamProvider<List<CaptureKeyword>>(
  (ref) => ref.watch(captureSettingsRepositoryProvider).watchKeywords(),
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

/// ¿Dio el permiso para leer los SMS que llegan? Igual, se vuelve a mirar.
final smsPermissionProvider = FutureProvider<bool>(
  (ref) => ref.watch(captureBridgeProvider).canReceiveSms(),
);

/// Los permisos que usa la captura.
enum CaptureNeed { sms, notifications }

/// Lo que está encendido pero le falta su permiso.
final captureMissingProvider = Provider<Set<CaptureNeed>>((ref) {
  final prefs = ref.watch(capturePreferencesProvider).value;
  if (prefs == null) return const {};
  return {
    if (prefs.readsSms && ref.watch(smsPermissionProvider).value == false)
      CaptureNeed.sms,
    if (prefs.readsNotifications &&
        ref.watch(capturePermissionProvider).value == false)
      CaptureNeed.notifications,
  };
});

/// Por qué el teléfono detiene la captura, aunque tenga permiso (D69).
enum CaptureBlock {
  /// No deja que la app arranque sola: si la cierra, deja de detectar.
  autoStart,

  /// No la conecta con las notificaciones.
  disconnected,
}

/// ¿El teléfono deja que la app arranque sola? `null` si no es de los que lo
/// impiden. Se vuelve a mirar junto con el permiso.
final captureAutoStartProvider = FutureProvider<bool?>((ref) async {
  final bridge = ref.watch(captureBridgeProvider);
  if (!bridge.isSupported) return null;
  await ref.watch(capturePermissionProvider.future);
  return bridge.canAutoStart();
});

/// Qué teléfono es y si le ahorra batería a la app. Se vuelve a mirar igual.
final phoneCareProvider = FutureProvider<PhoneCare?>((ref) async {
  final bridge = ref.watch(captureBridgeProvider);
  if (!bridge.isSupported) return null;
  await ref.watch(capturePermissionProvider.future);
  return bridge.phoneCare();
});

/// Lo que detiene la captura encendida y con permiso, o `null`. Al mirarlo la
/// vuelve a conectar; se repite cada vez que se vuelve a la app.
final captureBlockProvider = FutureProvider<CaptureBlock?>((ref) async {
  final bridge = ref.watch(captureBridgeProvider);
  final (sms, notifications) = ref.watch(
    capturePreferencesProvider.select(
      (p) => (p.value?.readsSms ?? false, p.value?.readsNotifications ?? false),
    ),
  );
  if (!bridge.isSupported) return null;
  final hears =
      notifications && await ref.watch(capturePermissionProvider.future);
  final reads = sms && await ref.watch(smsPermissionProvider.future);
  if (!hears && !reads) return null;
  final connected = !hears || await bridge.reconnect();
  if (await bridge.canAutoStart() == false) return CaptureBlock.autoStart;
  return connected ? null : CaptureBlock.disconnected;
});

/// Las apps de bancos que se ofrecen: las conocidas que están instaladas.
final installedBanksProvider = FutureProvider.autoDispose<Set<String>>(
  (ref) =>
      ref.watch(captureBridgeProvider).installedApps(ListenedApps.banks.keys),
);

/// Mantiene al teléfono escuchando lo que el usuario eligió y lleva a la
/// bandeja lo que llega con la app abierta.
final captureSyncProvider = Provider<void>((ref) {
  final bridge = ref.watch(captureBridgeProvider);
  if (!bridge.isSupported) return;
  final intake = ref.watch(captureIntakeProvider);
  final notifier = ref.watch(captureNotifierProvider);
  Future<void> guarded(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      debugPrint('Captura automática: ${e.runtimeType}');
    }
  }

  Future<void> attend() => guarded(() async {
    await intake.receiveFrom(bridge);
    await notifier.confirmTapped();
  });

  final signals = bridge.signals.listen(
    (signal) => switch (signal) {
      CaptureSignal.captured => unawaited(attend()),
      CaptureSignal.changed => ref.read(detectedRepositoryProvider).refresh(),
    },
  );
  ref
    ..onDispose(() => unawaited(signals.cancel()))
    // Reconecta al abrir la app, aunque ninguna pantalla lo esté mostrando.
    ..listen(captureBlockProvider, (_, _) {})
    // Lo que sale de la bandeja ya no necesita su aviso.
    ..listen(_pendingProvider, (_, next) {
      if (next is! AsyncData<List<DetectedTransaction>>) return;
      unawaited(
        guarded(() => bridge.keepNotices({for (final t in next.value) t.id})),
      );
    }, fireImmediately: true)
    ..listen(capturePreferencesProvider, (_, next) {
      final prefs = next.value;
      if (prefs == null) return;
      unawaited(
        guarded(
          () => bridge.listen(
            wallet: prefs.listenedWallet,
            banks: prefs.listenedBanks,
            sms: prefs.readsSms,
          ),
        ),
      );
      // Una app de mensajes agregada antes a mano, que solo el teléfono
      // reconoce.
      if (prefs.bankApps.isNotEmpty) {
        unawaited(
          guarded(() async {
            final messaging = await bridge.messagingApps();
            if (prefs.bankApps.any(messaging.contains)) {
              await ref
                  .read(captureSettingsRepositoryProvider)
                  .setBankApps(prefs.bankApps.difference(messaging));
            }
          }),
        );
      }
    }, fireImmediately: true);
  // Lo que llegó mientras la app abría.
  unawaited(attend());
});

/// Para el logro "Todo al día" (D109): cuántos esperan revisión y si ya se
/// confirmó alguno. `null` mientras carga.
final captureProgressProvider = Provider<({int pending, bool handled})?>((ref) {
  if (!ref.watch(_pendingProvider).hasValue ||
      !ref.watch(_recordedIdsProvider).hasValue) {
    return null;
  }
  return (
    pending: ref.watch(captureInboxProvider).length,
    handled: ref.watch(_recordedIdsProvider).value!.isNotEmpty,
  );
});

/// Bandeja "Movimientos detectados".
final captureInboxProvider = Provider<List<InboxItem>>((ref) {
  final pending = ref.watch(_pendingProvider).value ?? const [];
  if (pending.isEmpty) return const [];
  return CaptureInbox.build(
    pending: pending,
    accounts: [
      for (final b
          in ref.watch(accountBalancesProvider).value ??
              const <AccountBalance>[])
        b.account,
    ],
    debitCards: ref.watch(debitCardsProvider).value ?? const [],
    categories: ref.watch(categoriesProvider).value ?? const [],
    merchantRules: ref.watch(merchantRulesProvider).value ?? const [],
    recorded: ref.watch(transactionsProvider).value ?? const [],
    detectedIds: ref.watch(_recordedIdsProvider).value ?? const {},
    recurring: ref.watch(recurringRulesProvider).value ?? const [],
    aliases: ref.watch(recurringAliasesProvider).value ?? const {},
    tolerance:
        ref.watch(
          capturePreferencesProvider.select((p) => p.value?.tolerance),
        ) ??
        const RecurringTolerance(),
    aiCategories: ref.watch(aiCategoriesProvider),
  );
});

/// La bandeja tal como está ahora, sin pantallas: para los avisos, también con
/// la app cerrada.
Future<List<InboxItem>> readInbox(Ref ref) async {
  final detected = ref.read(detectedRepositoryProvider);
  final settings = ref.read(captureSettingsRepositoryProvider);
  final (
    pending,
    balances,
    debitCards,
    categories,
    merchantRules,
    recorded,
    detectedIds,
    (recurring, aliases, preferences),
  ) = await (
    detected.watchPending().first,
    ref.read(accountRepositoryProvider).watchBalances().first,
    ref.read(debitCardRepositoryProvider).watchAll().first,
    ref.read(categoryRepositoryProvider).watchAll().first,
    settings.watchMerchantRules().first,
    ref.read(ledgerRepositoryProvider).watchTransactions().first,
    detected.watchRecordedIds().first,
    (
      ref.read(recurringRepositoryProvider).watchRules().first,
      settings.watchRecurringAliases().first,
      settings.watchPreferences().first,
    ).wait,
  ).wait;
  return CaptureInbox.build(
    pending: pending,
    accounts: [for (final b in balances) b.account],
    debitCards: debitCards,
    categories: categories,
    merchantRules: merchantRules,
    recorded: recorded,
    detectedIds: detectedIds,
    recurring: recurring,
    aliases: aliases,
    tolerance: preferences.tolerance,
  );
}

/// Qué pasó con un mensaje.
enum CaptureResult { added, alreadyThere, sensitive, notATransaction }

/// Lo que dejó una importación: cuántos quedaron en la bandeja, cuántos ya
/// estaban, y cuántos de los mensajes no eran un movimiento.
typedef ImportedCaptures = ({int added, int alreadyThere, int ignored});

/// Cuánto hacia atrás se importan los mensajes del banco.
const importWindow = Duration(days: 90);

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

  /// Deja en la bandeja los movimientos de [messages], que el usuario pidió
  /// importar. Sin avisos: los está esperando.
  Future<ImportedCaptures> importMessages(List<RawCapture> messages) async {
    final pipeline = await _pipeline();
    final repo = _ref.read(detectedRepositoryProvider);
    final matched = <String>{};
    var fresh = 0;
    var alreadyThere = 0;
    var ignored = 0;
    var withAi = 0;
    for (final raw in messages) {
      try {
        var outcome = pipeline.read(raw);
        // La IA del teléfono tarda unos segundos por mensaje.
        if (outcome case CaptureExtracted(:final transaction)
            when transaction.confidence == CaptureConfidence.low) {
          if (withAi++ < _maxAiInImport) {
            outcome = await _withAi(pipeline, raw, outcome);
          }
        }
        if (outcome is! CaptureExtracted) {
          ignored++;
          continue;
        }
        final added = await repo.add(outcome.transaction, matched: matched);
        matched.add(added.id);
        added.isNew ? fresh++ : alreadyThere++;
      } on Object catch (e) {
        ignored++;
        debugPrint('No se pudo importar un mensaje: ${e.runtimeType}');
      }
    }
    return (added: fresh, alreadyThere: alreadyThere, ignored: ignored);
  }

  static const _maxAiInImport = 20;

  /// El lector, con los ajustes de este momento. No es un provider que los
  /// observe: con la app cerrada nadie lo mira, y Riverpod lo pausaría.
  Future<CapturePipeline> _pipeline() async {
    final settings = _ref.read(captureSettingsRepositoryProvider);
    final (templates, saved, keywords, profile) = await (
      _ref.read(captureTemplatesProvider.future),
      settings.watchTemplates().first,
      settings.watchKeywords().first,
      _ref.read(profileRepositoryProvider).get(),
    ).wait;
    return CapturePipeline(
      templates: [...saved, ...templates],
      keywords: keywords,
      mainCurrency: Currencies.byCode(profile.mainCurrencyCode),
    );
  }

  /// Lo que no se leyó bien se intenta con la IA del teléfono. Nunca lo
  /// sensible, ni un mensaje que no parece de dinero, salvo que el usuario lo
  /// haya pegado: podría ser personal.
  Future<CaptureOutcome> _withAi(
    CapturePipeline pipeline,
    RawCapture raw,
    CaptureOutcome outcome,
  ) async {
    final known = switch (outcome) {
      CaptureExtracted(:final transaction) => transaction,
      CaptureDropped() => null,
    };
    final wanted = known != null
        ? known.confidence == CaptureConfidence.low
        : raw.source == CaptureSource.manual &&
              (outcome as CaptureDropped).reason == DropReason.notATransaction;
    if (!wanted) return outcome;
    final ai = await _ref
        .read(captureAiProvider)
        .read(raw.text, pipeline.mainCurrency);
    if (ai == null || (known == null && ai.amount == null)) return outcome;
    return CaptureExtracted(pipeline.withAi(raw, ai, known: known));
  }

  Future<CaptureResult> _receive(RawCapture raw) async {
    final pipeline = await _pipeline();
    switch (await _withAi(pipeline, raw, pipeline.read(raw))) {
      case CaptureDropped(reason: DropReason.sensitive):
        return CaptureResult.sensitive;
      case CaptureDropped(reason: DropReason.notATransaction):
        return CaptureResult.notATransaction;
      case CaptureExtracted(:final transaction):
        final added = await _ref
            .read(detectedRepositoryProvider)
            .add(transaction);
        // Lo pegado a mano ya lo está viendo.
        if (raw.source != CaptureSource.manual) {
          await _ref
              .read(captureNotifierProvider)
              .announce(added.id, isNew: added.isNew);
        }
        return added.isNew ? CaptureResult.added : CaptureResult.alreadyThere;
    }
  }
}

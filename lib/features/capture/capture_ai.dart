import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/di.dart';
import '../../core/money/currency.dart';
import '../../domain/capture/capture.dart';
import '../../domain/capture/capture_inbox.dart';
import '../../domain/capture/device_ai.dart';
import '../../domain/categories/category.dart';

/// ¿Qué ofrece la IA del teléfono?
final deviceAiStatusProvider = FutureProvider.autoDispose<DeviceAiStatus>(
  (ref) => ref.watch(deviceAiProvider).status(),
);

/// Categoría que propuso para cada comercio. Solo mientras la app está
/// abierta: no es una regla del usuario, así que no se guarda.
final aiCategoriesProvider =
    NotifierProvider<AiCategories, Map<String, String>>(AiCategories.new);

final class AiCategories extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const {};

  void suggest(String merchantKey, String categoryId) =>
      state = {...state, merchantKey: categoryId};
}

final captureAiProvider = Provider<CaptureAi>(CaptureAi.new);

/// La IA del teléfono (capa 3), para lo que las demás capas no resolvieron.
/// Si no está, o falla, no pasa nada.
final class CaptureAi {
  CaptureAi(this._ref);

  final Ref _ref;
  static const _timeout = Duration(seconds: 20);

  /// Por lo que ya se preguntó: una sola vez cada cosa.
  final _asked = <String>{};
  bool _busy = false;

  Future<AiReading?> read(String text, Currency main) async {
    try {
      final ai = _ref.read(deviceAiProvider);
      if (await ai.status() != DeviceAiStatus.ready) return null;
      final answer = await ai
          .ask(AiExtractor.readPrompt(text))
          .timeout(_timeout);
      return answer == null ? null : AiExtractor.read(answer, text, main);
    } on Object catch (e) {
      // Solo el tipo: el mensaje del error podría traer datos.
      debugPrint('IA del teléfono: ${e.runtimeType}');
      return null;
    }
  }

  /// Repasa la bandeja: lo que llegó con la app cerrada, cuando no se puede
  /// usar, y los comercios sin categoría.
  Future<void> review(List<InboxItem> items) async {
    final todo = [
      for (final i in items)
        if (_isUnread(i.transaction) || _lacksCategory(i)) i,
    ];
    if (_busy || todo.isEmpty) return;
    _busy = true;
    try {
      final ai = _ref.read(deviceAiProvider);
      if (await ai.status() != DeviceAiStatus.ready) return;
      for (final item in todo) {
        if (_isUnread(item.transaction)) {
          await _reread(item.transaction);
        } else {
          await _categorize(ai, item.transaction);
        }
      }
    } on Object catch (e) {
      debugPrint('IA del teléfono: ${e.runtimeType}');
    } finally {
      _busy = false;
    }
  }

  bool _isUnread(DetectedTransaction t) =>
      t.confidence == CaptureConfidence.low &&
      t.maskedSnippet != null &&
      t.layer != ExtractionLayer.deviceAi &&
      !_asked.contains(t.id);

  bool _lacksCategory(InboxItem item) =>
      item.transaction.type == DetectedType.expense &&
      item.suggestion.category == null &&
      item.transaction.merchantKey != null &&
      !_asked.contains('categoría ${item.transaction.merchantKey}');

  Future<void> _reread(DetectedTransaction t) async {
    _asked.add(t.id);
    final found = await read(
      t.maskedSnippet!,
      Currencies.byCode(t.currencyCode),
    );
    if (found == null) return;
    await _ref.read(detectedRepositoryProvider).improve(t.id, (
      type: found.type,
      // Lo que ya se había leído por reglas es más seguro.
      amount: t.amount ?? found.amount,
      merchant: t.merchant ?? found.merchant,
      last4: t.last4 ?? found.last4,
      layer: ExtractionLayer.deviceAi,
      templateId: null,
    ));
  }

  Future<void> _categorize(DeviceAi ai, DetectedTransaction t) async {
    final key = t.merchantKey!;
    if (!_asked.add('categoría $key')) return;
    final byName = {
      for (final c
          in await _ref.read(categoryRepositoryProvider).watchAll().first)
        if (c.kind == CategoryKind.expense && !c.isArchived) c.name: c.id,
    };
    final answer = await ai
        .ask(AiExtractor.categoryPrompt(t.merchant!, byName.keys))
        .timeout(_timeout);
    if (answer == null) return;
    final id = byName[AiExtractor.category(answer, byName.keys)];
    if (id != null) _ref.read(aiCategoriesProvider.notifier).suggest(key, id);
  }
}

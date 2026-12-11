import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/di.dart';
import '../../app/hidden_amounts.dart';
import '../../core/local_date.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/profile/avatar_config.dart';
import '../../domain/profile/user_profile.dart';
import 'avatar_images.dart';
import 'today_widget_content.dart';

/// Mantiene al día el widget mientras la app está abierta (D71): lo actualiza
/// al registrar, editar o eliminar un gasto, al tocar el ojo y al cambiar de
/// avatar.
final todayWidgetSyncProvider = Provider<void>((ref) {
  if (!ref.watch(widgetBridgeProvider).isSupported) return;
  final widget = TodayWidgetUpdater(ref);
  void content(Object? _, Object? _) => unawaited(widget.refresh());
  ref
    ..listen(transactionsProvider, content, fireImmediately: true)
    ..listen(hiddenAmountsProvider, content)
    ..listen(profileProvider, (_, _) {
      unawaited(widget.refresh());
      unawaited(widget.refreshAvatar());
    }, fireImmediately: true);
});

final class TodayWidgetUpdater {
  TodayWidgetUpdater(this._ref);

  final Ref _ref;
  String? _saved;
  String? _avatar;
  Future<void> _last = Future.value();

  /// Guarda en el widget los gastos de hoy, si cambiaron.
  Future<void> refresh() => _inOrder(() async {
    final List<TransactionView>? transactions = _loaded(
      _ref.read(transactionsProvider),
    );
    final UserProfile? profile = _loaded(_ref.read(profileProvider));
    if (transactions == null || profile == null) return;
    // Sin esto, al abrir la app las cifras ocultas se verían un instante.
    await _ref.read(hiddenAmountsProvider.notifier).loaded;
    if (!_ref.mounted) return;
    final content = TodayWidgetContent.build(
      transactions,
      today: todayOf(_ref),
      mainCurrency: profile.mainCurrencyCode,
      hideAmounts: _ref.read(hiddenAmountsProvider),
    );
    if (content == _saved) return;
    await _ref.read(widgetBridgeProvider).save(content);
    _saved = content;
  });

  /// Vuelve a dibujar el avatar, si es otro.
  Future<void> refreshAvatar() => _inOrder(() async {
    final profile = _loaded(_ref.read(profileProvider));
    if (profile == null) return;
    final config = AvatarConfig.parse(profile.avatarKey);
    final key = AvatarImages.keyOf(config);
    if (key == _avatar) return;
    final bridge = _ref.read(widgetBridgeProvider);
    if (await bridge.avatarKey() != key) {
      await bridge.saveAvatar(key, await AvatarImages.draw(config));
    }
    _avatar = key;
  });

  static T? _loaded<T extends Object>(AsyncValue<T> value) =>
      value is AsyncData<T> ? value.value : null;

  /// Uno por uno: que no llegue último un cambio anterior. El widget es un
  /// complemento, un fallo aquí no puede afectar a la app.
  Future<void> _inOrder(Future<void> Function() action) =>
      _last = _last.then((_) async {
        if (!_ref.mounted) return;
        try {
          await action();
        } on Object catch (e) {
          // Solo el tipo: el mensaje podría traer datos.
          debugPrint('Widget: ${e.runtimeType}');
        }
      });
}

/// Lo mismo con la app cerrada, al confirmar un cobro desde su aviso.
Future<void> refreshTodayWidget(ProviderContainer container) async {
  final bridge = container.read(widgetBridgeProvider);
  if (!bridge.isSupported) return;
  final profile = await container.read(profileRepositoryProvider).get();
  final transactions = await container
      .read(ledgerRepositoryProvider)
      .watchTransactions()
      .first;
  var hide = true;
  try {
    hide = await container.read(securityRepositoryProvider).hideAmounts();
  } on Object {
    // Sin saberlo, mejor ocultarlas.
  }
  await bridge.save(
    TodayWidgetContent.build(
      transactions,
      today: LocalDate.fromDateTime(container.read(clockProvider).now()),
      mainCurrency: profile.mainCurrencyCode,
      hideAmounts: hide,
    ),
  );
}

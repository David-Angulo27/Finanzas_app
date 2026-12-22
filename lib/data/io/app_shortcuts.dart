import 'package:flutter/services.dart';

import '../../core/external_activity.dart';

/// Lo que pide un acceso directo (D89). Solo estos dos: el acceso no trae
/// datos (ni monto ni nota), así que cualquier otro valor se ignora.
enum ShortcutAction {
  expense,
  income;

  static ShortcutAction? parse(Object? value) => switch (value) {
    'expense' => expense,
    'income' => income,
    _ => null,
  };
}

/// Qué respondió el teléfono al ofrecer el mosaico.
enum TileOffer {
  added,
  already,
  declined,

  /// Antes de Android 13 no se puede ofrecer: se agrega a mano.
  unsupported,
  unavailable,
}

/// Los atajos del ícono de la app y el mosaico de los ajustes rápidos de
/// Android (D89). Las pruebas lo sustituyen.
abstract interface class AppShortcuts {
  /// El acceso que abrió la app (o que llegó con ella abierta), una sola vez.
  Future<ShortcutAction?> take();

  /// Avisa cuando llega un acceso con la app ya abierta.
  void listen(void Function() onArrived);

  void stopListening();

  Future<TileOffer> offerTile();
}

final class SystemAppShortcuts implements AppShortcuts {
  const SystemAppShortcuts(this._external);

  final ExternalActivity _external;

  static const _channel = MethodChannel('finanzas/shortcuts');

  @override
  Future<ShortcutAction?> take() async {
    try {
      return ShortcutAction.parse(await _channel.invokeMethod<Object>('take'));
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  @override
  void listen(void Function() onArrived) =>
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') onArrived();
      });

  @override
  void stopListening() => _channel.setMethodCallHandler(null);

  /// La ventana del sistema tapa la app: volver de ella no pide el PIN.
  @override
  Future<TileOffer> offerTile() => _external.run(() async {
    try {
      final answer = await _channel.invokeMethod<String>('addTile');
      return TileOffer.values.asNameMap()[answer] ?? TileOffer.unavailable;
    } on MissingPluginException {
      return TileOffer.unavailable;
    } on PlatformException {
      return TileOffer.unavailable;
    }
  });
}

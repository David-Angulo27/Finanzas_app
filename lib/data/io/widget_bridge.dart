import 'dart:io';

import 'package:flutter/services.dart';

import 'native_channel.dart';

/// Imágenes del avatar para los widgets, en PNG con fondo transparente: de
/// cuerpo completo y asomado, quieto y saludando.
typedef WidgetAvatar = ({
  Uint8List standing,
  Uint8List waving,
  Uint8List peek,
  Uint8List peekWaving,
});

/// Puente con los widgets de la pantalla de inicio del teléfono (D71, D82).
/// Solo Android: están en Kotlin (`TodayWidget.kt`) y muestran lo último que
/// se les guardó aquí.
abstract interface class WidgetBridge {
  bool get isSupported;

  /// Guarda qué mostrar (ver `TodayWidgetContent`) y actualiza el widget.
  Future<void> save(String content);

  /// De qué avatar son las imágenes guardadas; `null` si no hay.
  Future<String?> avatarKey();

  /// Si hay algún widget de Hoymoni en la pantalla de inicio (D111).
  Future<bool> hasWidget();

  Future<void> saveAvatar(String key, WidgetAvatar avatar);
}

final class NativeWidgetBridge implements WidgetBridge {
  const NativeWidgetBridge();

  static const _channel = MethodChannel('finanzas/widget');

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<void> save(String content) =>
      callNative<void>(_channel, 'save', content);

  @override
  Future<String?> avatarKey() => callNative<String>(_channel, 'avatarKey');

  @override
  Future<bool> hasWidget() async =>
      await callNative<bool>(_channel, 'hasWidget') ?? false;

  @override
  Future<void> saveAvatar(String key, WidgetAvatar avatar) =>
      callNative<void>(_channel, 'saveAvatar', {
        'key': key,
        'standing': avatar.standing,
        'waving': avatar.waving,
        'peek': avatar.peek,
        'peekWaving': avatar.peekWaving,
      });
}

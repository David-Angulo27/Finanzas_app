import 'dart:io';

import 'package:flutter/services.dart';

import 'native_channel.dart';

/// Imágenes del avatar para el widget, en PNG con fondo transparente.
typedef WidgetAvatar = ({Uint8List standing, Uint8List waving, Uint8List head});

/// Puente con el widget de la pantalla de inicio del teléfono (D71). Solo
/// Android: el widget está en Kotlin (`TodayWidget.kt`) y muestra lo último
/// que se le guardó aquí.
abstract interface class WidgetBridge {
  bool get isSupported;

  /// Guarda qué mostrar (ver `TodayWidgetContent`) y actualiza el widget.
  Future<void> save(String content);

  /// De qué avatar son las imágenes guardadas; `null` si no hay.
  Future<String?> avatarKey();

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
  Future<void> saveAvatar(String key, WidgetAvatar avatar) =>
      callNative<void>(_channel, 'saveAvatar', {
        'key': key,
        'standing': avatar.standing,
        'waving': avatar.waving,
        'head': avatar.head,
      });
}

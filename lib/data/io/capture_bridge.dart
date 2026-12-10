import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../domain/capture/capture.dart';

/// Lo que pasa en el teléfono con la captura.
enum CaptureSignal {
  /// Hay mensajes nuevos por leer.
  captured,

  /// Se leyeron con la app cerrada: la bandeja cambió por detrás.
  changed,
}

/// Puente con el teléfono: notificaciones de otras apps (D66). Solo Android.
abstract interface class CaptureBridge implements TransactionSource {
  /// En iOS ninguna app puede leer SMS ni notificaciones de otras.
  bool get isSupported;

  Stream<CaptureSignal> get signals;

  /// ¿El usuario dio acceso a las notificaciones? Lo puede quitar cuando
  /// quiera desde los ajustes del teléfono.
  Future<bool> isAllowed();

  /// Abre "Acceso a notificaciones" y espera a que el usuario vuelva.
  Future<void> openPermission();

  /// Qué apps escuchar. Las dos listas vacías = ninguna.
  Future<void> listen({
    required Set<String> wallet,
    required Set<String> sms,
    required bool directSms,
  });

  /// ¿Esta compilación puede leer SMS sin pasar por las notificaciones? Está
  /// apagado: Google Play exige aprobarlo (ver docs/CAPTURA.md).
  Future<bool> canReadSms();

  /// Pide el permiso para leer SMS.
  Future<void> askSms();

  /// Con la app cerrada: ya se leyó todo.
  Future<void> finished();
}

final class SystemCaptureBridge implements CaptureBridge {
  SystemCaptureBridge();

  static const _channel = MethodChannel('finanzas/capture');

  late final StreamController<CaptureSignal> _signals =
      StreamController.broadcast(
        onListen: () => _channel.setMethodCallHandler((call) async {
          final signal = CaptureSignal.values.asNameMap()[call.method];
          if (signal != null) _signals.add(signal);
        }),
        onCancel: () => _channel.setMethodCallHandler(null),
      );

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Set<CaptureSource> get provides => const {
    CaptureSource.sms,
    CaptureSource.googleWallet,
  };

  @override
  Stream<CaptureSignal> get signals => _signals.stream;

  @override
  Future<List<RawCapture>> take() async {
    final items = await _call<List<Object?>>('takeCaptures');
    return [
      for (final item in items ?? const <Object?>[])
        if (item case {
          'source': final String source,
          'text': final String text,
          'time': final int time,
        })
          if (CaptureSource.values.asNameMap()[source] case final known?)
            RawCapture(
              source: known,
              text: text,
              sender: item['sender'] as String?,
              receivedAt: DateTime.fromMillisecondsSinceEpoch(time),
            ),
    ];
  }

  @override
  Future<bool> isAllowed() async => await _call<bool>('isAllowed') ?? false;

  @override
  Future<void> openPermission() => _call<void>('openPermission');

  @override
  Future<void> listen({
    required Set<String> wallet,
    required Set<String> sms,
    required bool directSms,
  }) => _call<void>('listen', {
    'googleWallet': wallet.toList(),
    'sms': sms.toList(),
    'directSms': directSms,
  });

  @override
  Future<bool> canReadSms() async => await _call<bool>('canReadSms') ?? false;

  @override
  Future<void> askSms() => _call<void>('askSms');

  @override
  Future<void> finished() => _call<void>('finished');

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      // iOS, y las pruebas.
      return null;
    }
  }
}

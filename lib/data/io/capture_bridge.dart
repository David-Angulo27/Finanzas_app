import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../domain/capture/capture.dart';
import '../../domain/capture/capture_notice.dart';

/// Lo que pasa en el teléfono con la captura.
enum CaptureSignal {
  /// Hay mensajes nuevos por leer, o se tocó "Confirmar" en un aviso.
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

  /// El permiso no basta: el teléfono puede desconectar a la app (D69). La
  /// vuelve a conectar si hace falta y dice si quedó conectada.
  Future<bool> reconnect();

  /// ¿El teléfono deja que la app arranque sola ("Inicio automático" de
  /// Xiaomi)? `null`: no se sabe, o no es de los que lo impiden.
  Future<bool?> canAutoStart();

  /// Abre "Inicio automático" y espera a que el usuario vuelva.
  Future<void> openAutoStart();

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

  /// Muestra el aviso de un movimiento. Con [onlyIfShown], solo lo corrige si
  /// sigue a la vista.
  Future<void> showNotice(CaptureNotice notice, {bool onlyIfShown = false});

  /// Quita el aviso del movimiento [id]. Con [title], deja en su lugar uno que
  /// dice qué pasó, y que se va solo a menos que [stays].
  Future<void> closeNotice(
    String id, {
    String? title,
    String? body,
    bool stays = false,
  });

  /// Quita los avisos de los movimientos que ya no están en la bandeja.
  Future<void> keepNotices(Set<String> ids);

  /// Movimientos que el usuario confirmó desde su aviso, una sola vez.
  Future<List<String>> takeConfirmations();

  /// El movimiento cuyo aviso se tocó para abrir la app, una sola vez. Vacío:
  /// el resumen de varios.
  Future<String?> takeOpened();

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
  Future<bool> reconnect() async => await _call<bool>('reconnect') ?? false;

  @override
  Future<bool?> canAutoStart() => _call<bool>('autoStart');

  @override
  Future<void> openAutoStart() => _call<void>('openAutoStart');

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
  Future<void> showNotice(CaptureNotice notice, {bool onlyIfShown = false}) =>
      _call<void>('showNotice', {
        'id': notice.id,
        'kind': notice.kind.name,
        'title': notice.title,
        'body': notice.body,
        'confirm': notice.canConfirm,
        'onlyIfShown': onlyIfShown,
      });

  @override
  Future<void> closeNotice(
    String id, {
    String? title,
    String? body,
    bool stays = false,
  }) => _call<void>('closeNotice', {
    'id': id,
    'title': title,
    'body': body,
    'stays': stays,
  });

  @override
  Future<void> keepNotices(Set<String> ids) =>
      _call<void>('keepNotices', {'ids': ids.toList()});

  @override
  Future<List<String>> takeConfirmations() async =>
      (await _call<List<Object?>>('takeConfirmations'))?.cast<String>() ??
      const [];

  @override
  Future<String?> takeOpened() => _call<String>('takeOpened');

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

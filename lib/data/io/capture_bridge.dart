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

/// Qué contestó el usuario cuando el teléfono le pidió un permiso.
enum PhoneAnswer {
  granted,
  denied,

  /// Dijo que no del todo: el teléfono ya no pregunta, solo se cambia en sus
  /// ajustes.
  blocked,
}

/// Lo que se necesita saber del teléfono para que no detenga la captura.
typedef PhoneCare = ({
  /// Fabricante y marca, como los dice Android ("Xiaomi POCO").
  String maker,

  /// ¿Hoymoni ya está fuera de la optimización de batería?
  bool batteryFree,
});

/// Puente con el teléfono: los SMS y las notificaciones de Google Wallet y de
/// las apps de bancos (D66, D76). Solo Android.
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

  /// Qué teléfono es y si le ahorra batería a Hoymoni. `null`: no se sabe.
  Future<PhoneCare?> phoneCare();

  /// Abre la lista de optimización de batería y espera a que el usuario
  /// vuelva. `false` si el teléfono no tiene esa pantalla.
  Future<bool> openBattery();

  /// Qué escuchar: avisos de esas apps y, con [sms], los SMS que lleguen.
  Future<void> listen({
    required Set<String> wallet,
    required Set<String> banks,
    required bool sms,
  });

  /// ¿El usuario dio el permiso para leer los SMS que llegan?
  Future<bool> canReceiveSms();

  /// Pide el permiso para los SMS que llegan. Antes hay que explicarlo
  /// (`showDisclosure`).
  Future<PhoneAnswer> askReceiveSms();

  /// Pide el permiso para los SMS ya guardados. Igual: primero se explica.
  Future<PhoneAnswer> askReadSms();

  /// Los SMS guardados desde [since] que parecen de un banco por quién los
  /// envía. Solo cuando el usuario pide importarlos.
  Future<List<RawCapture>> bankMessages(DateTime since);

  /// Las apps de mensajes de este teléfono: nunca se escuchan.
  Future<Set<String>> messagingApps();

  /// Cuáles de [apps] están instaladas.
  Future<Set<String>> installedApps(Iterable<String> apps);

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
    CaptureSource.bankApp,
  };

  @override
  Stream<CaptureSignal> get signals => _signals.stream;

  @override
  Future<List<RawCapture>> take() async =>
      _messages(await _call<List<Object?>>('takeCaptures'));

  static List<RawCapture> _messages(List<Object?>? items) => [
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
            alsoReceivedAt: switch (item['alsoTime']) {
              final int also => DateTime.fromMillisecondsSinceEpoch(also),
              _ => null,
            },
          ),
  ];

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
  Future<PhoneCare?> phoneCare() async =>
      switch (await _call<Map<Object?, Object?>>('phoneCare')) {
        {'maker': final String maker, 'batteryFree': final bool free} => (
          maker: maker,
          batteryFree: free,
        ),
        _ => null,
      };

  @override
  Future<bool> openBattery() async {
    try {
      await _call<void>('openBattery');
      return true;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> listen({
    required Set<String> wallet,
    required Set<String> banks,
    required bool sms,
  }) => _call<void>('listen', {
    'googleWallet': wallet.toList(),
    'bankApp': banks.toList(),
    'sms': sms,
  });

  @override
  Future<bool> canReceiveSms() async =>
      await _call<bool>('canReceiveSms') ?? false;

  @override
  Future<PhoneAnswer> askReceiveSms() => _ask('askReceiveSms');

  @override
  Future<PhoneAnswer> askReadSms() => _ask('askReadSms');

  Future<PhoneAnswer> _ask(String method) async =>
      PhoneAnswer.values.asNameMap()[await _call<String>(method)] ??
      PhoneAnswer.denied;

  @override
  Future<List<RawCapture>> bankMessages(DateTime since) async => _messages(
    await _call<List<Object?>>('bankMessages', {
      'since': since.millisecondsSinceEpoch,
    }),
  );

  @override
  Future<Set<String>> messagingApps() async => {
    ...?(await _call<List<Object?>>('messagingApps'))?.cast<String>(),
  };

  @override
  Future<Set<String>> installedApps(Iterable<String> apps) async => {
    ...?(await _call<List<Object?>>('installedApps', {
      'apps': apps.toList(),
    }))?.cast<String>(),
  };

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

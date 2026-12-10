import 'dart:async';

import 'package:finanzas_app/data/io/capture_bridge.dart';
import 'package:finanzas_app/domain/capture/capture.dart';

/// Notificaciones de mentira.
class FakeCaptureBridge implements CaptureBridge {
  FakeCaptureBridge({this.allowed = false});

  bool allowed;

  /// Qué apps quedó escuchando el teléfono.
  Set<String> wallet = const {};
  Set<String> sms = const {};

  int opened = 0;
  final _pending = <RawCapture>[];
  final _signals = StreamController<CaptureSignal>.broadcast();

  /// Llega una notificación.
  void arrive(RawCapture message) {
    _pending.add(message);
    _signals.add(CaptureSignal.captured);
  }

  @override
  bool get isSupported => true;

  @override
  Set<CaptureSource> get provides => const {
    CaptureSource.sms,
    CaptureSource.googleWallet,
  };

  @override
  Stream<CaptureSignal> get signals => _signals.stream;

  @override
  Future<List<RawCapture>> take() async {
    final items = [..._pending];
    _pending.clear();
    return items;
  }

  @override
  Future<bool> isAllowed() async => allowed;

  /// El usuario da el permiso.
  @override
  Future<void> openPermission() async {
    opened++;
    allowed = true;
  }

  @override
  Future<void> listen({
    required Set<String> wallet,
    required Set<String> sms,
    required bool directSms,
  }) async {
    this.wallet = wallet;
    this.sms = sms;
  }

  @override
  Future<bool> canReadSms() async => false;

  @override
  Future<void> askSms() async {}

  @override
  Future<void> finished() async {}
}

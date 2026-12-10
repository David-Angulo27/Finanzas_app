import 'dart:async';

import 'package:finanzas_app/data/io/capture_bridge.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_notice.dart';

/// Notificaciones de mentira.
class FakeCaptureBridge implements CaptureBridge {
  FakeCaptureBridge({this.allowed = false, this.isSupported = true});

  bool allowed;

  @override
  final bool isSupported;

  /// Lo que responde el usuario cuando se le pide el permiso.
  bool grants = true;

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

  /// El usuario da el permiso (o no, según [grants]).
  @override
  Future<void> openPermission() async {
    opened++;
    allowed = grants;
  }

  /// Si el teléfono la tiene conectada, y si la deja arrancar sola.
  bool connected = true;
  bool? autoStart;

  int reconnections = 0;

  @override
  Future<bool> reconnect() async {
    reconnections++;
    return connected;
  }

  @override
  Future<bool?> canAutoStart() async => autoStart;

  /// El usuario activa "Inicio automático".
  @override
  Future<void> openAutoStart() async {
    autoStart = true;
    connected = true;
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

  /// Avisos a la vista, y los que dicen qué pasó al confirmar.
  final notices = <String, CaptureNotice>{};
  final results = <String>[];
  final _confirmations = <String>[];

  /// El aviso que se tocó para abrir la app.
  String? openedNotice;

  /// El usuario toca "Confirmar" en el aviso [id].
  void tapConfirm(String id) {
    _confirmations.add(id);
    _signals.add(CaptureSignal.captured);
  }

  @override
  Future<void> showNotice(
    CaptureNotice notice, {
    bool onlyIfShown = false,
  }) async {
    if (onlyIfShown && !notices.containsKey(notice.id)) return;
    notices[notice.id] = notice;
  }

  @override
  Future<void> closeNotice(
    String id, {
    String? title,
    String? body,
    bool stays = false,
  }) async {
    notices.remove(id);
    if (title != null) results.add([title, ?body].join(': '));
  }

  @override
  Future<void> keepNotices(Set<String> ids) async =>
      notices.removeWhere((id, _) => !ids.contains(id));

  @override
  Future<List<String>> takeConfirmations() async {
    final ids = [..._confirmations];
    _confirmations.clear();
    return ids;
  }

  @override
  Future<String?> takeOpened() async {
    final id = openedNotice;
    openedNotice = null;
    return id;
  }

  @override
  Future<void> finished() async {}
}

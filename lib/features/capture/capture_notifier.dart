import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/di.dart';
import '../../domain/capture/capture_inbox.dart';
import '../../domain/capture/capture_notice.dart';
import '../../domain/errors.dart';
import 'capture_providers.dart';

/// Avisa de los movimientos detectados y atiende el botón "Confirmar" de la
/// notificación (D66). Funciona igual con la app cerrada.
final captureNotifierProvider = Provider<CaptureNotifier>(CaptureNotifier.new);

final class CaptureNotifier {
  const CaptureNotifier(this._ref);

  final Ref _ref;

  /// Muestra la notificación del movimiento [id], si el usuario la quiere. Con
  /// [isNew] en falso solo corrige la que aún esté a la vista.
  ///
  /// Nunca falla: el movimiento ya está en la bandeja, que es lo que importa.
  Future<void> announce(String id, {required bool isNew}) async {
    try {
      final profile = await _ref.read(profileRepositoryProvider).get();
      if (!profile.notificationsEnabled) return;
      final prefs = await _ref
          .read(notificationPreferencesRepositoryProvider)
          .watch()
          .first;
      final item = await _item(id);
      if (item == null) return;
      final notice = CaptureNotices.of(item, prefs);
      if (notice == null) return;
      await _ref
          .read(captureBridgeProvider)
          .showNotice(notice, onlyIfShown: !isNew);
    } on Object catch (e) {
      _report(e);
    }
  }

  /// Registra lo que el usuario confirmó desde las notificaciones.
  Future<void> confirmTapped() async {
    final bridge = _ref.read(captureBridgeProvider);
    for (final id in await bridge.takeConfirmations()) {
      await _confirm(id);
    }
  }

  Future<void> _confirm(String id) async {
    final bridge = _ref.read(captureBridgeProvider);
    try {
      final item = await _item(id);
      // Ya se había confirmado o descartado.
      if (item == null) return await bridge.closeNotice(id);
      // Algo cambió desde que se avisó: ahora hay que mirarlo.
      final draft = item.isSure ? item.suggestion.draft : null;
      if (draft == null) return await _askToReview(id);
      await _ref
          .read(detectedRepositoryProvider)
          .confirm(id, draft, _ref.read(clockProvider).now());
      final done = CaptureNotices.confirmed(item);
      await bridge.closeNotice(id, title: done.title, body: done.body);
    } on DomainException {
      await _askToReview(id);
    } on Object catch (e) {
      _report(e);
      await _askToReview(id);
    }
  }

  Future<void> _askToReview(String id) async {
    try {
      await _ref
          .read(captureBridgeProvider)
          .closeNotice(
            id,
            title: 'No se confirmó',
            body: 'Toca para revisarlo.',
            stays: true,
          );
    } on Object catch (e) {
      _report(e);
    }
  }

  Future<InboxItem?> _item(String id) async =>
      (await readInbox(_ref)).where((i) => i.transaction.id == id).firstOrNull;

  // Solo el tipo: el mensaje del error podría traer datos.
  void _report(Object e) => debugPrint('Aviso de captura: ${e.runtimeType}');
}

import 'dart:io';

import 'package:flutter/services.dart';

/// Programa en el teléfono la exportación semanal a Google Sheets
/// (WorkManager, D87). Es una tarea aparte de las copias en Drive: si una
/// falla o está apagada, la otra sigue igual. Solo Android.
abstract interface class SheetsSchedule {
  /// Cada semana, la primera dentro de [firstDelay]. Con [replace], vuelve a
  /// contar; sin él, deja la que ya estaba.
  Future<void> schedule({
    required Duration firstDelay,
    required bool wifiOnly,
    bool replace = false,
  });

  /// Pide una cuanto antes: el teléfono no la hizo a tiempo.
  Future<void> catchUp({required bool wifiOnly});

  Future<void> cancel();

  /// Con la app cerrada: ya se terminó. Con [retry], se intenta más tarde.
  Future<void> finished({required bool retry});
}

final class SystemSheetsSchedule implements SheetsSchedule {
  const SystemSheetsSchedule();

  static const _channel = MethodChannel('finanzas/sheets');

  Future<void> _call(String method, [Object? arguments]) async {
    if (Platform.isAndroid) await _channel.invokeMethod(method, arguments);
  }

  @override
  Future<void> schedule({
    required Duration firstDelay,
    required bool wifiOnly,
    bool replace = false,
  }) => _call('schedule', {
    'delayMinutes': firstDelay.inMinutes,
    'wifiOnly': wifiOnly,
    'replace': replace,
  });

  @override
  Future<void> catchUp({required bool wifiOnly}) =>
      _call('catchUp', {'wifiOnly': wifiOnly});

  @override
  Future<void> cancel() => _call('cancel');

  @override
  Future<void> finished({required bool retry}) =>
      _call('finished', retry ? 'retry' : 'done');
}

import 'dart:io';

import 'package:flutter/services.dart';

import '../../domain/backup/drive_backup.dart';

/// Programa en el teléfono las copias automáticas en Drive (WorkManager,
/// D77). Solo Android.
abstract interface class BackupSchedule {
  /// Cada cuánto y con qué internet. Con [replace], empieza a contar de
  /// nuevo; sin él, deja la que ya estaba.
  Future<void> schedule(
    DriveFrequency frequency, {
    required bool wifiOnly,
    bool replace = false,
  });

  /// Pide una cuanto antes: el teléfono no la hizo a tiempo.
  Future<void> catchUp({required bool wifiOnly});

  Future<void> cancel();

  /// Con la app cerrada: ya se terminó. Con [retry], se intenta más tarde.
  Future<void> finished({required bool retry});
}

final class SystemBackupSchedule implements BackupSchedule {
  const SystemBackupSchedule();

  static const _channel = MethodChannel('finanzas/backup');

  Future<void> _call(String method, [Object? arguments]) async {
    if (Platform.isAndroid) await _channel.invokeMethod(method, arguments);
  }

  @override
  Future<void> schedule(
    DriveFrequency frequency, {
    required bool wifiOnly,
    bool replace = false,
  }) => _call('schedule', {
    'days': frequency.days,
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

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/errors.dart';
import '../io/native_channel.dart';

/// Saca una copia del teléfono o trae una para restaurarla. El archivo es de
/// la persona: Hoymoni no guarda copias en servidores propios (D56). Las
/// pruebas lo sustituyen.
abstract interface class BackupExchange {
  /// Abre Google Drive para guardar la copia. Lanza [DomainException] si
  /// Drive no está en el teléfono.
  Future<void> saveToDrive(File file);

  /// "Guardar como" del sistema (Descargas, Drive, una memoria…). `true` si
  /// se guardó; `false` si la persona canceló.
  Future<bool> saveElsewhere(File file);

  /// Copia local del archivo elegido, o `null` si el usuario cancela.
  Future<File?> pick();
}

/// Android: intents del sistema por el canal `finanzas/files`, sin permisos
/// de almacenamiento ni de Drive (la persona elige dónde guardar).
/// iOS: la hoja "Compartir", que incluye Drive y "Guardar en Archivos".
final class SystemBackupExchange implements BackupExchange {
  const SystemBackupExchange();

  static const _channel = MethodChannel('finanzas/files');

  static const driveMissing = DomainException(
    'No encontramos Google Drive en este teléfono. Usa "Guardar en otro '
    'lugar" y elige dónde guardarla.',
  );

  @override
  Future<void> saveToDrive(File file) async {
    if (Platform.isIOS) {
      await _share(file);
      return;
    }
    final opened = await callNative<bool>(_channel, 'saveToDrive', {
      'path': file.path,
    });
    if (opened != true) throw driveMissing;
  }

  @override
  Future<bool> saveElsewhere(File file) async {
    if (Platform.isIOS) return _share(file);
    final saved = await callNative<bool>(_channel, 'saveBackupAs', {
      'path': file.path,
    });
    return saved ?? false;
  }

  Future<bool> _share(File file) async {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: 'application/octet-stream')],
        subject: 'Copia de seguridad de Hoymoni',
      ),
    );
    return result.status == ShareResultStatus.success;
  }

  /// El lado Android copia el archivo elegido a la caché de la app sin
  /// cargarlo en memoria (puede pesar decenas de MB por los comprobantes).
  @override
  Future<File?> pick() async {
    final path = await callNative<String>(_channel, 'pickBackup');
    return path == null ? null : File(path);
  }
}

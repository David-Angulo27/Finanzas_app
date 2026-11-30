import 'dart:io';

import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

import '../io/native_channel.dart';

/// Saca una copia del teléfono (hoja "Compartir": Drive, correo…) o trae
/// una para restaurarla (selector de archivos). Las pruebas lo sustituyen.
abstract interface class BackupExchange {
  Future<void> share(File file);

  /// Copia local del archivo elegido, o `null` si el usuario cancela.
  Future<File?> pick();
}

final class SystemBackupExchange implements BackupExchange {
  const SystemBackupExchange();

  static const _channel = MethodChannel('finanzas/files');

  @override
  Future<void> share(File file) async {
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            file.path,
            mimeType: file.path.endsWith('.zip')
                ? 'application/zip'
                : 'application/octet-stream',
          ),
        ],
        subject: 'Copia de seguridad — Finanzas',
      ),
    );
  }

  /// El lado Android copia el archivo elegido a la caché de la app sin
  /// cargarlo en memoria (puede pesar decenas de MB por los comprobantes).
  @override
  Future<File?> pick() async {
    final path = await callNative<String>(_channel, 'pickBackup');
    return path == null ? null : File(path);
  }
}

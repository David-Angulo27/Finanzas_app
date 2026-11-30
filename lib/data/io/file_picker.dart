import 'package:flutter/services.dart';

import 'native_channel.dart';
import 'table_file.dart';

/// Elige un archivo del teléfono (selector del sistema). Las pruebas lo
/// sustituyen por uno falso.
abstract interface class FilePicker {
  /// `null` si el usuario cancela.
  Future<PickedFile?> pickSpreadsheet();
}

/// Usa el selector de documentos de Android (ACTION_OPEN_DOCUMENT) mediante
/// un canal propio: no requiere permisos de almacenamiento ni librerías
/// externas. (D34)
final class SystemFilePicker implements FilePicker {
  const SystemFilePicker();

  static const _channel = MethodChannel('finanzas/files');

  @override
  Future<PickedFile?> pickSpreadsheet() async {
    final result = await callNativeMap(_channel, 'pickFile', {
      'mimeTypes': [
        'text/csv',
        'text/comma-separated-values',
        'text/plain',
        'application/csv',
        'application/vnd.ms-excel',
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'application/octet-stream',
      ],
    });
    if (result == null) return null;
    return PickedFile(result['name']! as String, result['bytes']! as Uint8List);
  }
}

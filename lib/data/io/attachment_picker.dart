import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/attachments/attachment.dart';

/// Obtiene un comprobante: una foto con la cámara o un archivo del teléfono.
/// Las pruebas lo sustituyen por uno falso.
abstract interface class AttachmentPicker {
  /// Foto, factura o PDF del teléfono. `null` si el usuario cancela.
  Future<AttachmentFile?> pickFile();

  /// Foto con la cámara. `null` si el usuario cancela.
  Future<AttachmentFile?> takePhoto();
}

/// Usa el canal propio `finanzas/files` (D34): el lado Android abre el
/// selector o la cámara y devuelve las fotos ya comprimidas a JPEG (lado
/// mayor 1600 px, calidad 80), con la orientación corregida. No pide
/// permisos de almacenamiento ni de cámara.
final class SystemAttachmentPicker implements AttachmentPicker {
  const SystemAttachmentPicker();

  static const _channel = MethodChannel('finanzas/files');

  @override
  Future<AttachmentFile?> pickFile() => _call('pickAttachment', {
    'mimeTypes': ['image/*', AttachmentRules.pdf],
  });

  @override
  Future<AttachmentFile?> takePhoto() => _call('takePhoto');

  Future<AttachmentFile?> _call(String method, [Object? arguments]) async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      method,
      arguments,
    );
    if (result == null) return null;
    return AttachmentFile(
      name: result['name']! as String,
      mimeType: result['mimeType']! as String,
      bytes: result['bytes']! as Uint8List,
    );
  }
}

/// Carpeta privada de los comprobantes (no la ven otras apps ni la galería).
Future<Directory> defaultAttachmentDirectory() async => Directory(
  p.join((await getApplicationSupportDirectory()).path, 'comprobantes'),
);

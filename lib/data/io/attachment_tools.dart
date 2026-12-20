import 'package:flutter/services.dart';

import '../../domain/attachments/attachment.dart';
import '../../domain/errors.dart';
import 'native_channel.dart';

/// Lo que se hace con un comprobante ya guardado y necesita al teléfono:
/// miniaturas, páginas de un PDF y abrirlo con otra app (D84). Las pruebas lo
/// sustituyen.
abstract interface class AttachmentTools {
  /// Crea en [target] la miniatura de una foto o de un PDF. `false` si no se
  /// pudo.
  Future<bool> thumbnail(String path, String target, {required bool isPdf});

  Future<int> pdfPageCount(String path);

  /// La página [index] como imagen, de unos [width] píxeles de ancho.
  Future<Uint8List> pdfPage(String path, int index, int width);

  /// Abre una copia con otra app del teléfono. Lanza [DomainException] si no
  /// hay ninguna.
  Future<void> open(String path, {required String name, required String mime});
}

final class SystemAttachmentTools implements AttachmentTools {
  const SystemAttachmentTools();

  static const _channel = MethodChannel('finanzas/attachments');

  static const _unreadable = DomainException(
    'No se puede mostrar este PDF aquí (quizá tiene contraseña). Ábrelo con '
    'otra app.',
  );

  @override
  Future<bool> thumbnail(
    String path,
    String target, {
    required bool isPdf,
  }) async {
    try {
      return await callNative<bool>(_channel, 'thumbnail', {
            'path': path,
            'target': target,
            'pdf': isPdf,
          }) ??
          false;
    } on PlatformException {
      return false;
    } on DomainException {
      return false;
    }
  }

  @override
  Future<int> pdfPageCount(String path) async {
    try {
      return (await callNative<int>(_channel, 'pdfCount', {'path': path}))!;
    } on PlatformException {
      throw _unreadable;
    }
  }

  @override
  Future<Uint8List> pdfPage(String path, int index, int width) async {
    try {
      return (await callNative<Uint8List>(_channel, 'pdfPage', {
        'path': path,
        'page': index,
        'width': width,
      }))!;
    } on PlatformException {
      throw _unreadable;
    }
  }

  @override
  Future<void> open(
    String path, {
    required String name,
    required String mime,
  }) async {
    try {
      await callNative<void>(_channel, 'open', {
        'path': path,
        'name': name,
        'mimeType': mime,
      });
    } on PlatformException catch (e) {
      throw DomainException(e.message ?? 'No se pudo abrir el archivo.');
    }
  }
}

extension AttachmentKindTools on AttachmentKind {
  bool get hasThumbnail =>
      this == AttachmentKind.image || this == AttachmentKind.pdf;
}

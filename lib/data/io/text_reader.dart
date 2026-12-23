import 'package:flutter/services.dart';

import '../../domain/errors.dart';
import '../../domain/invoices/receipt_reader.dart';

/// Lee el texto de una imagen guardada, en el teléfono y sin internet (ML Kit
/// dentro de la app, D103). Las pruebas lo sustituyen.
abstract interface class TextReader {
  /// Las líneas de la imagen de [path], con su posición.
  Future<List<TextLine>> readImage(String path);
}

final class MlKitTextReader implements TextReader {
  const MlKitTextReader();

  static const _channel = MethodChannel('finanzas/text');
  static const _unreadable = DomainException('No se pudo leer esa imagen.');
  static const _downloading = DomainException(
    'Google Play está preparando el lector de recibos (solo la primera vez). '
    'Inténtalo de nuevo en un momento.',
  );

  @override
  Future<List<TextLine>> readImage(String path) async {
    try {
      final raw = await _channel.invokeListMethod<Map<Object?, Object?>>(
        'readText',
        {'path': path},
      );
      return [
        for (final m in raw ?? const <Map<Object?, Object?>>[])
          if (m['text'] case final String text)
            TextLine(
              text,
              left: (m['left'] as int?) ?? 0,
              top: (m['top'] as int?) ?? 0,
              right: (m['right'] as int?) ?? 0,
              bottom: (m['bottom'] as int?) ?? 0,
            ),
      ];
    } on PlatformException catch (e) {
      throw e.code == 'downloading' ? _downloading : _unreadable;
    } on MissingPluginException {
      // Sin el lado nativo (escritorio) no hay lector.
      return const [];
    }
  }
}

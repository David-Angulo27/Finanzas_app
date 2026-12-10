import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// De dónde se descargan los formatos de mensajes (D66).
abstract interface class TemplateDownload {
  /// El archivo, sin revisar. Falla si no hay red.
  Future<String> fetch();
}

/// El mismo archivo que viene con la app, en su versión más nueva. Solo se
/// descarga: la petición no lleva ningún dato del usuario ni del teléfono.
final class HttpTemplateDownload implements TemplateDownload {
  const HttpTemplateDownload();

  static final _file = Uri.https(
    'raw.githubusercontent.com',
    '/David-Angulo27/Finanzas_app/main/assets/capture/plantillas.json',
  );
  static const _maxBytes = 256 * 1024;
  static const _timeout = Duration(seconds: 15);

  @override
  Future<String> fetch() async {
    final client = HttpClient()
      ..userAgent = null
      ..connectionTimeout = _timeout;
    try {
      return await _read(client).timeout(_timeout);
    } finally {
      client.close(force: true);
    }
  }

  Future<String> _read(HttpClient client) async {
    final request = await client.getUrl(_file);
    request.followRedirects = false;
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw HttpException('Respuesta ${response.statusCode}');
    }
    final bytes = BytesBuilder(copy: false);
    await for (final part in response) {
      bytes.add(part);
      if (bytes.length > _maxBytes) {
        throw const HttpException('El archivo es demasiado grande');
      }
    }
    return utf8.decode(bytes.takeBytes());
  }
}

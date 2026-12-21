import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../../domain/backup/drive_backup.dart';
import '../../domain/sheets/sheets_export.dart';
import '../backup/drive_client.dart';

/// Una pestaña de la hoja, como la ve la API.
final class SheetTab {
  const SheetTab({
    required this.id,
    required this.title,
    this.bandIds = const [],
    this.hasFilter = false,
  });

  final int id;
  final String title;

  /// Colores alternados que tiene puestos (se quitan antes de reescribirla).
  final List<int> bandIds;
  final bool hasFilter;
}

/// La hoja "Hoymoni" en el Drive de la persona (D87). Solo toca los archivos
/// que creó la app (`drive.file`): nunca busca ni lee otros. Las pruebas usan
/// una en memoria. Todo puede lanzar [SheetsException].
abstract interface class SheetsFiles {
  /// La cuenta de Google que dio el permiso.
  Future<String> accountEmail(String? email);

  /// Crea la carpeta "Hoymoni" (o usa [folderId] si todavía existe) y una
  /// hoja vacía dentro.
  Future<({String folderId, String spreadsheetId})> create(
    String? email, {
    String? folderId,
  });

  /// Si el archivo sigue en el Drive y no está en la papelera.
  Future<bool> exists(String? email, String fileId);

  /// Las pestañas de la hoja.
  Future<List<SheetTab>> tabs(String? email, String spreadsheetId);

  /// Aplica [requests] de una vez: o todos o ninguno.
  Future<void> update(
    String? email,
    String spreadsheetId,
    List<Map<String, Object?>> requests,
  );
}

/// Las API de Google Drive y Google Sheets, con `HttpClient`, como las copias
/// (D77). Los mensajes de error de Google no se guardan ni se imprimen: pueden
/// traer partes de la hoja.
final class GoogleSheetsClient implements SheetsFiles {
  GoogleSheetsClient(
    this._access, {
    Uri? drive,
    Uri? sheets,
    this.timeout = _defaultTimeout,
  }) : _drive = drive ?? Uri.https('www.googleapis.com'),
       _sheets = sheets ?? Uri.https('sheets.googleapis.com');

  static const _defaultTimeout = Duration(seconds: 45);
  static const _folderType = 'application/vnd.google-apps.folder';
  static const _sheetType = 'application/vnd.google-apps.spreadsheet';

  final DriveAccess _access;
  final Uri _drive;
  final Uri _sheets;

  /// Sin respuesta en este tiempo, no hay conexión.
  final Duration timeout;

  @override
  Future<String> accountEmail(String? email) => _send(email, (call) async {
    final json = await call.json(
      'GET',
      _drive.replace(
        path: '/drive/v3/about',
        queryParameters: {'fields': 'user(emailAddress)'},
      ),
    );
    return (json['user']! as Map)['emailAddress']! as String;
  });

  @override
  Future<({String folderId, String spreadsheetId})> create(
    String? email, {
    String? folderId,
  }) => _send(email, (call) async {
    var folder = folderId;
    if (folder == null || !await _exists(call, folder)) {
      final made = await call.json(
        'POST',
        _files(),
        body: {'name': SheetsExportRules.folderName, 'mimeType': _folderType},
      );
      folder = made['id']! as String;
    }
    final sheet = await call.json(
      'POST',
      _files(),
      body: {
        'name': SheetsExportRules.fileName,
        'mimeType': _sheetType,
        'parents': [folder],
      },
    );
    return (folderId: folder, spreadsheetId: sheet['id']! as String);
  });

  @override
  Future<bool> exists(String? email, String fileId) =>
      _send(email, (call) => _exists(call, fileId));

  Future<bool> _exists(_Call call, String id) async {
    try {
      final json = await call.json(
        'GET',
        _drive.replace(
          path: '/drive/v3/files/${Uri.encodeComponent(id)}',
          queryParameters: {'fields': 'id,trashed'},
        ),
      );
      return json['trashed'] != true;
    } on _NotFound {
      return false;
    }
  }

  @override
  Future<List<SheetTab>> tabs(String? email, String spreadsheetId) =>
      _send(email, (call) async {
        final Map<String, Object?> json;
        try {
          json = await call.json(
            'GET',
            _sheet(spreadsheetId, '', {
              'fields':
                  'sheets(properties(sheetId,title),'
                  'bandedRanges(bandedRangeId),basicFilter(range))',
            }),
          );
        } on _NotFound {
          throw SheetsException(SheetsProblem.sheetMissing);
        }
        return [
          for (final s
              in (json['sheets'] as List? ?? const [])
                  .cast<Map<String, Object?>>())
            SheetTab(
              id: (s['properties']! as Map)['sheetId']! as int,
              title: (s['properties']! as Map)['title']! as String,
              bandIds: [
                for (final b
                    in (s['bandedRanges'] as List? ?? const [])
                        .cast<Map<String, Object?>>())
                  b['bandedRangeId']! as int,
              ],
              hasFilter: s['basicFilter'] != null,
            ),
        ];
      });

  @override
  Future<void> update(
    String? email,
    String spreadsheetId,
    List<Map<String, Object?>> requests,
  ) => _send(email, (call) async {
    try {
      final response = await call.open(
        'POST',
        _sheet(spreadsheetId, ':batchUpdate', {'fields': 'spreadsheetId'}),
        body: {'requests': requests},
      );
      await response.drain<void>();
    } on _NotFound {
      throw SheetsException(SheetsProblem.sheetMissing);
    }
  });

  Uri _files() => _drive.replace(
    path: '/drive/v3/files',
    queryParameters: {'fields': 'id'},
  );

  Uri _sheet(String id, String suffix, Map<String, String> query) =>
      _sheets.replace(
        path: '/v4/spreadsheets/${Uri.encodeComponent(id)}$suffix',
        queryParameters: query,
      );

  /// Hace [action] con un permiso vigente. Si Google ya no acepta el que
  /// estaba guardado, pide otro una vez, sin preguntarle nada a la persona.
  Future<T> _send<T>(
    String? email,
    Future<T> Function(_Call call) action,
  ) async {
    for (var retry = false; ; retry = true) {
      final String? token;
      try {
        token = await _access.token(email: email);
      } on DriveException catch (e) {
        throw SheetsException(switch (e.problem) {
          DriveProblem.cancelled => SheetsProblem.cancelled,
          _ => SheetsProblem.unavailable,
        });
      }
      if (token == null) throw SheetsException(SheetsProblem.notAllowed);
      final client = HttpClient()
        ..userAgent = null
        ..connectionTimeout = timeout;
      try {
        return await action(_Call(client, token, timeout));
      } on _Expired {
        if (retry) throw SheetsException(SheetsProblem.notAllowed);
        await _access.forget(token);
      } on _NotFound {
        throw SheetsException(SheetsProblem.sheetMissing);
      } on SheetsException {
        rethrow;
      } on SocketException {
        throw SheetsException(SheetsProblem.offline);
      } on TimeoutException {
        throw SheetsException(SheetsProblem.offline);
      } on HandshakeException {
        throw SheetsException(SheetsProblem.offline);
      } on HttpException {
        throw SheetsException(SheetsProblem.offline);
      } on FormatException {
        throw SheetsException(SheetsProblem.unavailable);
      } on TypeError {
        // Una respuesta que no es la de la API (p. ej. una red con portal).
        throw SheetsException(SheetsProblem.unavailable);
      } finally {
        client.close(force: true);
      }
    }
  }
}

final class _Expired implements Exception {
  const _Expired();
}

final class _NotFound implements Exception {
  const _NotFound();
}

final class _Call {
  const _Call(this._client, this._token, this._timeout);

  final HttpClient _client;
  final String _token;
  final Duration _timeout;

  Future<HttpClientResponse> open(
    String method,
    Uri uri, {
    Object? body,
  }) async {
    final request = await _client.openUrl(method, uri);
    request
      ..followRedirects = false
      ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    if (body != null) {
      final bytes = utf8.encode(jsonEncode(body));
      request
        ..contentLength = bytes.length
        ..headers.contentType = ContentType.json
        ..add(bytes);
    }
    final response = await request.close().timeout(_timeout);
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return response;
    }
    await _fail(response);
  }

  Future<Map<String, Object?>> json(
    String method,
    Uri uri, {
    Object? body,
  }) async {
    final response = await open(method, uri, body: body);
    final text = await utf8.decodeStream(response).timeout(_timeout);
    return (jsonDecode(text) as Map).cast<String, Object?>();
  }

  Future<Never> _fail(HttpClientResponse response) async {
    final text = await utf8.decodeStream(response).timeout(_timeout);
    throw switch (response.statusCode) {
      HttpStatus.unauthorized => const _Expired(),
      HttpStatus.notFound => const _NotFound(),
      HttpStatus.forbidden when text.contains('storageQuotaExceeded') =>
        SheetsException(SheetsProblem.storageFull),
      // La API de Sheets no está activada en el proyecto de Google Cloud.
      HttpStatus.forbidden
          when text.contains('SERVICE_DISABLED') ||
              text.contains('accessNotConfigured') =>
        SheetsException(SheetsProblem.unavailable),
      HttpStatus.forbidden
          when text.contains('insufficientPermissions') ||
              text.contains('ACCESS_TOKEN_SCOPE_INSUFFICIENT') ||
              text.contains('PERMISSION_DENIED') =>
        SheetsException(SheetsProblem.notAllowed),
      _ => SheetsException(SheetsProblem.unavailable),
    };
  }
}

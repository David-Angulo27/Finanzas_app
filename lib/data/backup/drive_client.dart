import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:flutter/services.dart';
import 'package:google_sign_in_platform_interface/google_sign_in_platform_interface.dart';

import '../../domain/backup/drive_backup.dart';

/// El permiso de Google para la carpeta oculta de Hoymoni en el Drive de la
/// persona. Es independiente de la cuenta de la app: sirve sin ella (D77).
abstract interface class DriveAccess {
  /// En iPhone todavía no.
  bool get isSupported;

  /// Un permiso temporal, o `null` si no lo hay. Solo con [ask] puede abrir
  /// la ventana de Google. [email]: la cuenta que ya se usó.
  Future<String?> token({String? email, bool ask = false});

  /// Olvida un permiso que Google ya no acepta, para pedir uno nuevo.
  Future<void> forget(String token);

  /// Quita el acceso de Hoymoni en la cuenta de Google.
  Future<void> revoke(String email);
}

final class GoogleDriveAccess implements DriveAccess {
  /// [scope]: la carpeta oculta de las copias (D77) o, para Google Sheets,
  /// solo los archivos que crea la app (D87).
  const GoogleDriveAccess({this.scope = DriveBackupRules.scope});

  final String scope;

  GoogleSignInPlatform get _google => GoogleSignInPlatform.instance;

  @override
  bool get isSupported => Platform.isAndroid;

  @override
  Future<String?> token({String? email, bool ask = false}) async {
    try {
      final data = await _google.clientAuthorizationTokensForScopes(
        ClientAuthorizationTokensForScopesParameters(
          request: AuthorizationRequestDetails(
            scopes: [scope],
            userId: null,
            email: email,
            promptIfUnauthorized: ask,
          ),
        ),
      );
      return data?.accessToken;
    } on GoogleSignInException catch (e) {
      throw DriveException(switch (e.code) {
        GoogleSignInExceptionCode.canceled ||
        GoogleSignInExceptionCode.interrupted => DriveProblem.cancelled,
        _ => DriveProblem.unavailable,
      });
    } on PlatformException {
      throw DriveException(DriveProblem.unavailable);
    }
  }

  @override
  Future<void> forget(String token) => _google.clearAuthorizationToken(
    ClearAuthorizationTokenParams(accessToken: token),
  );

  @override
  Future<void> revoke(String email) async {
    // El complemento solo quita el acceso de las cuentas que usó en esta
    // ejecución.
    if (await token(email: email) == null) return;
    try {
      await _google.disconnect(const DisconnectParams());
    } on PlatformException {
      throw DriveException(DriveProblem.unavailable);
    }
  }
}

/// Las copias en la carpeta oculta de Hoymoni (`appDataFolder`). Solo recibe
/// archivos ya cifrados. Las pruebas usan una en memoria. Todo puede lanzar
/// [DriveException].
abstract interface class DriveFiles {
  /// La cuenta de Google que dio el permiso.
  Future<String> accountEmail(String? email);

  /// De la más nueva a la más vieja.
  Future<List<DriveCopy>> list(String? email);

  /// Sube [file] y comprueba que llegó igual.
  Future<void> upload(String? email, File file, String name);

  Future<void> download(String? email, DriveCopy copy, File target);

  Future<void> delete(String? email, Iterable<DriveCopy> copies);
}

/// La API de Google Drive.
final class DriveClient implements DriveFiles {
  DriveClient(this._access, {Uri? api, this.timeout = _defaultTimeout})
    : _api = api ?? Uri.https('www.googleapis.com');

  static const _defaultTimeout = Duration(seconds: 30);
  static const _folder = 'appDataFolder';

  final DriveAccess _access;
  final Uri _api;

  /// Sin respuesta en este tiempo, no hay conexión.
  final Duration timeout;

  @override
  Future<String> accountEmail(String? email) => _send(email, (call) async {
    final json = await call.json(
      'GET',
      _uri('/drive/v3/about', {'fields': 'user(emailAddress)'}),
    );
    return (json['user']! as Map)['emailAddress']! as String;
  });

  @override
  Future<List<DriveCopy>> list(String? email) => _send(email, (call) async {
    final copies = <DriveCopy>[];
    String? page;
    do {
      final json = await call.json(
        'GET',
        _uri('/drive/v3/files', {
          'spaces': _folder,
          'fields': 'nextPageToken,files(id,name,size,createdTime)',
          'pageSize': '100',
          'pageToken': ?page,
        }),
      );
      for (final f
          in (json['files'] as List? ?? const [])
              .cast<Map<String, Object?>>()) {
        copies.add(
          DriveCopy(
            id: f['id']! as String,
            name: f['name']! as String,
            size: int.tryParse('${f['size']}') ?? 0,
            createdAt: DateTime.parse(f['createdTime']! as String).toLocal(),
          ),
        );
      }
      page = json['nextPageToken'] as String?;
    } while (page != null);
    return copies..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  });

  @override
  Future<void> upload(String? email, File file, String name) async {
    final size = await file.length();
    final md5 = '${await crypto.md5.bind(file.openRead()).first}';
    await _send(email, (call) async {
      final start = await call.open(
        'POST',
        _uri('/upload/drive/v3/files', {
          'uploadType': 'resumable',
          'fields': 'id,md5Checksum',
        }),
        headers: {
          'X-Upload-Content-Type': 'application/octet-stream',
          'X-Upload-Content-Length': '$size',
        },
        body: {
          'name': name,
          'parents': [_folder],
        },
      );
      await start.drain<void>();
      final target = _api.resolve(
        start.headers.value(HttpHeaders.locationHeader) ?? '',
      );
      // El permiso no se entrega a nadie más que a Google.
      if (target.host != _api.host || target.scheme != _api.scheme) {
        throw DriveException(DriveProblem.unavailable);
      }
      final json = await call.json('PUT', target, file: file, size: size);
      if (json['md5Checksum'] != md5) {
        await call.delete('${json['id']}');
        throw DriveException(DriveProblem.failed);
      }
    });
  }

  @override
  Future<void> download(String? email, DriveCopy copy, File target) =>
      _send(email, (call) async {
        final response = await call.open(
          'GET',
          _uri('/drive/v3/files/${Uri.encodeComponent(copy.id)}', {
            'alt': 'media',
          }),
        );
        await target.parent.create(recursive: true);
        final sink = target.openWrite();
        try {
          await sink.addStream(response.timeout(timeout));
        } finally {
          await sink.close();
        }
      });

  @override
  Future<void> delete(String? email, Iterable<DriveCopy> copies) =>
      _send(email, (call) async {
        for (final c in copies) {
          await call.delete(c.id);
        }
      });

  Uri _uri(String path, Map<String, String> query) =>
      _api.replace(path: path, queryParameters: query);

  /// Hace [action] con un permiso vigente. Si Google ya no acepta el que
  /// estaba guardado, pide otro una vez, sin preguntarle nada a la persona.
  Future<T> _send<T>(
    String? email,
    Future<T> Function(_Call call) action,
  ) async {
    for (var retry = false; ; retry = true) {
      final token = await _access.token(email: email);
      if (token == null) throw DriveException(DriveProblem.notAllowed);
      final client = HttpClient()
        ..userAgent = null
        ..connectionTimeout = timeout;
      try {
        return await action(_Call(client, token, _api, timeout));
      } on _Expired {
        if (retry) throw DriveException(DriveProblem.notAllowed);
        await _access.forget(token);
      } on DriveException {
        rethrow;
      } on SocketException {
        throw DriveException(DriveProblem.offline);
      } on TimeoutException {
        throw DriveException(DriveProblem.offline);
      } on HandshakeException {
        throw DriveException(DriveProblem.offline);
      } on HttpException {
        throw DriveException(DriveProblem.offline);
      } on FormatException {
        throw DriveException(DriveProblem.unavailable);
      } on TypeError {
        // Una respuesta que no es la de la API (p. ej. una red con portal).
        throw DriveException(DriveProblem.unavailable);
      } finally {
        client.close(force: true);
      }
    }
  }
}

final class _Expired implements Exception {
  const _Expired();
}

final class _Call {
  const _Call(this._client, this._token, this._api, this._timeout);

  final HttpClient _client;
  final String _token;
  final Uri _api;
  final Duration _timeout;

  Future<HttpClientResponse> open(
    String method,
    Uri uri, {
    Map<String, String> headers = const {},
    Object? body,
    File? file,
    int? size,
  }) async {
    final request = await _client.openUrl(method, uri);
    request
      ..followRedirects = false
      ..headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    headers.forEach(request.headers.set);
    if (file != null) {
      request
        ..contentLength = size!
        ..headers.contentType = ContentType.binary;
      await request.addStream(file.openRead());
    } else if (body != null) {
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
    File? file,
    int? size,
  }) async {
    final response = await open(method, uri, file: file, size: size);
    final text = await utf8.decodeStream(response).timeout(_timeout);
    return (jsonDecode(text) as Map).cast<String, Object?>();
  }

  /// Si ya no estaba, también sirve.
  Future<void> delete(String id) async {
    final request = await _client.deleteUrl(
      _api.replace(path: '/drive/v3/files/${Uri.encodeComponent(id)}'),
    );
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
    final response = await request.close().timeout(_timeout);
    if (response.statusCode == HttpStatus.notFound ||
        (response.statusCode >= 200 && response.statusCode < 300)) {
      await response.drain<void>();
      return;
    }
    await _fail(response);
  }

  Future<Never> _fail(HttpClientResponse response) async {
    final text = await utf8.decodeStream(response).timeout(_timeout);
    throw switch (response.statusCode) {
      HttpStatus.unauthorized => const _Expired(),
      HttpStatus.forbidden when text.contains('storageQuotaExceeded') =>
        DriveException(DriveProblem.storageFull),
      HttpStatus.forbidden
          when text.contains('insufficientPermissions') ||
              text.contains('ACCESS_TOKEN_SCOPE_INSUFFICIENT') =>
        DriveException(DriveProblem.notAllowed),
      _ => DriveException(DriveProblem.unavailable),
    };
  }
}

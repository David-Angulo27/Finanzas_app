import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/backup/backup_cipher.dart';
import 'package:finanzas_app/data/backup/backup_restorer.dart';
import 'package:finanzas_app/data/backup/backup_service.dart';
import 'package:finanzas_app/data/backup/drive_backup_repository.dart';
import 'package:finanzas_app/data/backup/drive_backup_service.dart';
import 'package:finanzas_app/data/backup/drive_client.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/domain/backup/drive_backup.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_drive.dart';
import '../helpers/full_database.dart';

const password = 'clave-inventada-77';
const cipher = BackupCipher(iterations: 1000);

/// Copias automáticas en Drive (D77).
void main() {
  late Directory root;
  late AppDatabase db;
  late AppPaths paths;
  late MemorySecureStore store;
  late DriveBackupRepository repo;
  late FakeDriveAccess access;
  late FixedClock clock;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('drive_test');
    final file = File(p.join(root.path, 'finanzas.sqlite'));
    paths = AppPaths(
      databaseFile: () async => file,
      attachmentsDirectory: () async =>
          Directory(p.join(root.path, 'comprobantes')),
      workDirectory: () async => Directory(p.join(root.path, 'respaldos')),
      exportDirectory: () async => Directory(p.join(root.path, 'cache')),
    );
    db = AppDatabase(
      DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true),
    );
    store = MemorySecureStore();
    repo = DriveBackupRepository(store);
    access = FakeDriveAccess();
    clock = FixedClock(DateTime(2026, 12, 19, 10));
  });
  tearDown(() async {
    await db.close();
    root.deleteSync(recursive: true);
  });

  DriveBackupService service(DriveFiles drive) => DriveBackupService(
    BackupService(db, paths, clock, cipher: cipher),
    repo,
    access,
    drive,
    paths,
    clock,
  );
  BackupRestorer restorer() => BackupRestorer(
    paths,
    currentSchemaVersion: AppDatabase.currentSchemaVersion,
    cipher: cipher,
  );
  Future<void> activate(DriveBackupService s) async {
    final email = await s.authorize();
    await s.activate(
      email: email,
      password: password,
      frequency: DriveFrequency.weekly,
      wifiOnly: true,
    );
  }

  /// ¿Queda algo legible de los datos?
  bool isReadable(List<int> bytes) {
    final text = latin1.decode(bytes);
    return text.contains('SQLite format') ||
        text.contains('manifest') ||
        text.contains('Prueba ') ||
        // Un .zip sin cifrar.
        text.startsWith('PK');
  }

  group('El servicio', () {
    late FakeDriveFiles drive;
    late DriveBackupService s;
    setUp(() {
      drive = FakeDriveFiles();
      s = service(drive);
    });

    test('lo que llega a Drive está cifrado y solo abre con la '
        'contraseña', () async {
      await fillEveryTable(db, photo: 'foto.jpg', pdf: 'recibo.pdf');
      await activate(s);
      expect(await s.run(), isNull);
      final copy = (await s.copies(driveEmail)).single;
      expect(copy.name, endsWith('.cifrado'));
      final bytes = drive.files[copy]!;
      expect(BackupCipher.looksEncrypted(bytes), isTrue);
      expect(isReadable(bytes), isFalse);

      final file = await s.download(driveEmail, copy);
      await expectLater(
        restorer().inspect(file),
        throwsA(isA<BackupPasswordRequired>()),
      );
      await expectLater(
        restorer().inspect(file, password: 'otra-contraseña'),
        throwsA(isA<DomainException>()),
      );
      final inspection = await restorer().inspect(file, password: password);
      expect(inspection.canRestore, isTrue);
      expect(inspection.counts, await countRecords(db));
      // Nada queda en el teléfono mientras tanto, salvo lo que se revisa.
      expect(
        Directory(p.join(root.path, 'respaldos', 'drive-lista')).existsSync(),
        isFalse,
      );
      final state = await repo.load();
      expect((state.lastSuccessAt, state.failures), (clock.now(), 0));
    });

    test('la contraseña nunca se guarda, y cada copia se cifra '
        'distinto', () async {
      await fillEveryTable(db, photo: 'foto.jpg', pdf: 'recibo.pdf');
      await activate(s);
      await s.run();
      await s.run(inBackground: true);
      expect(store.values.values.join(), isNot(contains(password)));
      // Con la misma clave, otro nonce (bytes 28 a 40).
      final [a, b] = drive.files.values.toList();
      expect(a.sublist(12, 28), b.sublist(12, 28));
      expect(a.sublist(28, 40), isNot(b.sublist(28, 40)));
    });

    test('deja las últimas 5', () async {
      await fillEveryTable(db, photo: 'foto.jpg', pdf: 'recibo.pdf');
      await activate(s);
      for (var i = 0; i < 7; i++) {
        expect(await s.run(), isNull);
      }
      expect(
        [for (final c in await s.copies(driveEmail)) c.id],
        ['copia-6', 'copia-5', 'copia-4', 'copia-3', 'copia-2'],
      );
    });

    test('una app vacía no reemplaza las copias buenas', () async {
      await db.customSelect('SELECT 1').get();
      await activate(s);
      expect(await s.run(), DriveProblem.nothingToSave);
      expect(drive.files, isEmpty);
      expect((await repo.load()).failures, 0);
    });

    test('cuenta las fallas, y una correcta las borra', () async {
      await fillEveryTable(db, photo: 'foto.jpg', pdf: 'recibo.pdf');
      await activate(s);
      drive.problem = DriveProblem.offline;
      for (var i = 1; i <= 3; i++) {
        expect(await s.run(), DriveProblem.offline);
        expect((await repo.load()).failures, i);
      }
      expect((await repo.load()).needsAttention, isTrue);
      drive.problem = null;
      expect(await s.run(), isNull);
      expect((await repo.load()).needsAttention, isFalse);
    });

    test('apagada no hace nada', () async {
      await fillEveryTable(db, photo: 'foto.jpg', pdf: 'recibo.pdf');
      expect(await s.run(), isNull);
      expect(drive.files, isEmpty);
      expect((access.tokens, access.asked), (0, 0));
    });

    test('si la persona no da el permiso, no se activa', () async {
      access.grants = false;
      await expectLater(
        activate(s),
        throwsA(
          isA<DriveException>().having(
            (e) => e.problem,
            'motivo',
            DriveProblem.cancelled,
          ),
        ),
      );
      expect(store.values, isEmpty);
    });

    test('desactivar olvida la clave y quita el acceso; borrar las copias es '
        'aparte', () async {
      await fillEveryTable(db, photo: 'foto.jpg', pdf: 'recibo.pdf');
      await activate(s);
      await s.run();
      expect(await s.deactivate(deleteCopies: false), isTrue);
      expect(store.values, isEmpty);
      expect(access.revoked, [driveEmail]);
      expect(drive.files, hasLength(1));

      await activate(s);
      // Sin internet no se pueden borrar: todo sigue como estaba.
      drive.problem = DriveProblem.offline;
      await expectLater(
        s.deactivate(deleteCopies: true),
        throwsA(isA<DriveException>()),
      );
      expect((await repo.load()).isEnabled, isTrue);
      drive.problem = null;
      await s.deactivate(deleteCopies: true);
      expect(drive.files, isEmpty);
    });
  });

  group('La API de Drive', () {
    late _DriveServer server;
    late DriveClient client;
    setUp(() async {
      server = await _DriveServer.start();
      access.allowed = true;
      client = DriveClient(access, api: server.uri);
    });
    tearDown(() => server.close());

    test('sube, lista, descarga y borra, solo en la carpeta de la '
        'app', () async {
      await fillEveryTable(db, photo: 'foto.jpg', pdf: 'recibo.pdf');
      final s = service(client);
      await activate(s);
      expect((await repo.load()).email, driveEmail);
      expect(await s.run(), isNull);

      final stored = server.files.values.single;
      expect(BackupCipher.looksEncrypted(stored.bytes), isTrue);
      expect(isReadable(stored.bytes), isFalse);
      expect(stored.parents, ['appDataFolder']);
      expect(server.spaces, everyElement('appDataFolder'));

      final copy = (await s.copies(driveEmail)).single;
      expect(copy.size, stored.bytes.length);
      final file = await s.download(driveEmail, copy);
      expect(file.readAsBytesSync(), stored.bytes);
      expect(
        (await restorer().inspect(file, password: password)).canRestore,
        isTrue,
      );
      await s.deleteCopies(driveEmail, [copy, copy]);
      expect(server.files, isEmpty);
    });

    test('un permiso vencido se renueva una vez, sin preguntar', () async {
      server.rejected = {'permiso-1'};
      expect(await client.list(driveEmail), isEmpty);
      expect(access.forgotten, ['permiso-1']);
      expect(access.asked, 0);
      server.rejected = {'permiso-3', 'permiso-4'};
      await expectLater(
        client.list(driveEmail),
        _fails(DriveProblem.notAllowed),
      );
    });

    test('cada error, con su motivo', () async {
      for (final (status, reason, problem) in [
        (403, 'storageQuotaExceeded', DriveProblem.storageFull),
        (403, 'insufficientPermissions', DriveProblem.notAllowed),
        (403, 'rateLimitExceeded', DriveProblem.unavailable),
        (500, 'backendError', DriveProblem.unavailable),
        // Una red con portal de acceso.
        (200, '<html>Inicia sesión</html>', DriveProblem.unavailable),
      ]) {
        server.answer = (status, reason);
        await expectLater(
          client.list(driveEmail),
          _fails(problem),
          reason: reason,
        );
      }
      access.allowed = false;
      await expectLater(
        client.list(driveEmail),
        _fails(DriveProblem.notAllowed),
      );
    });

    test('sin conexión lo dice', () async {
      await server.close();
      await expectLater(client.list(driveEmail), _fails(DriveProblem.offline));
    });

    test('si llegó dañada, no cuenta como copia', () async {
      server.damages = true;
      final file = File(p.join(root.path, 'x'))..writeAsStringSync('cifrado');
      await expectLater(
        client.upload(driveEmail, file, 'x.cifrado'),
        _fails(DriveProblem.failed),
      );
      expect(server.files, isEmpty);
    });
  });

  // Las copias usan la carpeta oculta (D77) y Google Sheets, solo los archivos
  // que crea la app (D87). Nunca drive, drive.readonly ni spreadsheets.
  test('en el código solo están los permisos de la carpeta de la app y de sus '
      'propios archivos', () {
    final scopes = {
      for (final f in Directory('lib').listSync(recursive: true))
        if (f is File && f.path.endsWith('.dart'))
          for (final m in RegExp(
            r'googleapis\.com/auth/[\w.]+',
          ).allMatches(f.readAsStringSync()))
            m[0]!,
    };
    expect(scopes, {
      'googleapis.com/auth/drive.appdata',
      'googleapis.com/auth/drive.file',
    });
  });
}

Matcher _fails(DriveProblem problem) =>
    throwsA(isA<DriveException>().having((e) => e.problem, 'motivo', problem));

typedef _Stored = ({String name, List<Object?> parents, List<int> bytes});

/// Lo que se usa de la API de Google Drive, en este mismo equipo.
final class _DriveServer {
  _DriveServer._(this._server) {
    _server.listen(_handle);
  }

  static Future<_DriveServer> start() async =>
      _DriveServer._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));

  final HttpServer _server;
  final files = <String, _Stored>{};
  final spaces = <String?>[];
  final _starting = <String, Map<String, Object?>>{};
  Set<String> rejected = {};
  (int, String)? answer;
  bool damages = false;

  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}');
  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final body = [for (final part in await request.toList()) ...part];
    final response = request.response;
    final path = request.uri.path;
    final token = request.headers
        .value('authorization')!
        .replaceFirst('Bearer ', '');
    Future<void> send(Object? json, [int status = 200]) async {
      response.statusCode = status;
      response.write(json is String ? json : jsonEncode(json));
      await response.close();
    }

    if (rejected.contains(token)) return send('', 401);
    if (answer case (final status, final text)?) return send(text, status);
    switch ((request.method, path)) {
      case ('GET', '/drive/v3/about'):
        return send({
          'user': {'emailAddress': driveEmail},
        });
      case ('GET', '/drive/v3/files'):
        spaces.add(request.uri.queryParameters['spaces']);
        return send({
          'files': [
            for (final MapEntry(:key, :value) in files.entries)
              {
                'id': key,
                'name': value.name,
                'size': '${value.bytes.length}',
                'createdTime': '2026-12-19T15:00:00.000Z',
              },
          ],
        });
      case ('POST', '/upload/drive/v3/files'):
        final id = 'f${_starting.length}';
        _starting[id] = jsonDecode(utf8.decode(body)) as Map<String, Object?>;
        response.headers.set('location', '$uri/subir/$id');
        return send('');
      case ('PUT', final target) when target.startsWith('/subir/'):
        final id = request.uri.pathSegments.last;
        final info = _starting[id]!;
        final bytes = damages ? [1, 2, 3] : body;
        files[id] = (
          name: info['name']! as String,
          parents: info['parents']! as List<Object?>,
          bytes: bytes,
        );
        return send({'id': id, 'md5Checksum': '${crypto.md5.convert(bytes)}'});
      case ('GET', _):
        response.add(files[request.uri.pathSegments.last]!.bytes);
        await response.close();
      case ('DELETE', _):
        final found = files.remove(request.uri.pathSegments.last) != null;
        response.statusCode = found ? 204 : 404;
        await response.close();
      case _:
        return send('', 400);
    }
  }
}

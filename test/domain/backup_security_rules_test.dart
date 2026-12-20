import 'package:finanzas_app/domain/backup/backup.dart';
import 'package:finanzas_app/domain/security/security.dart';
import 'package:flutter_test/flutter_test.dart';

BackupManifest manifest({
  int formatVersion = 1,
  int schemaVersion = 7,
  List<BackupFileEntry> attachments = const [],
}) => BackupManifest(
  formatVersion: formatVersion,
  schemaVersion: schemaVersion,
  createdAt: DateTime.utc(2026, 11, 30, 15, 20),
  database: const BackupFileEntry(
    path: 'finanzas.sqlite',
    size: 100,
    sha256: 'aaa',
  ),
  attachments: attachments,
  counts: const {'transactions': 12},
);

const photo = BackupFileEntry(
  path: 'comprobantes/f1.jpg',
  size: 50,
  sha256: 'bbb',
);

void main() {
  group('Copias de seguridad (§36)', () {
    test('el manifiesto se lee igual a como se escribió', () {
      final original = manifest(attachments: [photo]);
      final read = BackupManifest.fromJson(original.toJson());
      expect(read.schemaVersion, 7);
      expect(read.createdAt, DateTime.utc(2026, 11, 30, 15, 20));
      expect(read.database.sha256, 'aaa');
      expect(read.attachments.single.path, 'comprobantes/f1.jpg');
      expect(read.counts, {'transactions': 12});
    });

    test('un manifiesto ajeno o incompleto se rechaza', () {
      expect(
        () => BackupManifest.fromJson({'format': 'otra-app'}),
        throwsFormatException,
      );
      expect(
        () => BackupManifest.fromJson({'format': BackupManifest.format}),
        throwsFormatException,
      );
    });

    test('una copia de una versión más nueva no se puede restaurar', () {
      expect(
        BackupRules.checkManifest(manifest(), currentSchemaVersion: 7),
        isEmpty,
      );
      for (final m in [
        manifest(schemaVersion: 8),
        manifest(formatVersion: BackupManifest.currentFormatVersion + 1),
      ]) {
        final problems = BackupRules.checkManifest(m, currentSchemaVersion: 7);
        expect(BackupRules.canRestore(problems), isFalse);
      }
      // Una más antigua sí: se actualiza al restaurarla.
      expect(
        BackupRules.canRestore(
          BackupRules.checkManifest(
            manifest(schemaVersion: 3),
            currentSchemaVersion: 7,
          ),
        ),
        isTrue,
      );
      expect(BackupRules.canRestore(BackupRules.checkSchema(0, 7)), isFalse);
    });

    test('base de datos alterada bloquea; comprobante dañado solo avisa', () {
      final m = manifest(attachments: [photo]);
      expect(
        BackupRules.checkFiles(m, {
          'finanzas.sqlite': (size: 100, sha256: 'aaa'),
          'comprobantes/f1.jpg': (size: 50, sha256: 'bbb'),
        }),
        isEmpty,
      );
      expect(
        BackupRules.canRestore(
          BackupRules.checkFiles(m, {
            'finanzas.sqlite': (size: 100, sha256: 'otro'),
          }),
        ),
        isFalse,
      );
      expect(
        BackupRules.canRestore(BackupRules.checkFiles(m, const {})),
        isFalse,
      );
      final damaged = BackupRules.checkFiles(m, {
        'finanzas.sqlite': (size: 100, sha256: 'aaa'),
        'comprobantes/f1.jpg': (size: 49, sha256: 'bbb'),
      });
      expect(damaged.single.blocking, isFalse);
      expect(damaged.single.message, startsWith('1 comprobante'));
    });

    test('revisión de la base de datos', () {
      expect(
        BackupRules.checkDatabase(
          integrityOk: true,
          foreignKeyViolations: 0,
          attachmentsWithoutFile: 0,
        ),
        isEmpty,
      );
      expect(
        BackupRules.canRestore(
          BackupRules.checkDatabase(
            integrityOk: true,
            foreignKeyViolations: 2,
            attachmentsWithoutFile: 0,
          ),
        ),
        isFalse,
      );
      final missing = BackupRules.checkDatabase(
        integrityOk: true,
        foreignKeyViolations: 0,
        attachmentsWithoutFile: 3,
      );
      expect(BackupRules.canRestore(missing), isTrue);
      expect(missing.single.message, startsWith('3 comprobantes'));
    });

    test('solo se extraen rutas seguras de la copia', () {
      for (final ok in [
        'finanzas.sqlite',
        'manifest.json',
        'comprobantes/abc.jpg',
      ]) {
        expect(BackupRules.isSafeEntry(ok), isTrue, reason: ok);
      }
      for (final bad in [
        '../finanzas.sqlite',
        '/data/x',
        'comprobantes/../../x',
        'comprobantes/sub/x.jpg',
        'comprobantes/..',
        'otra/x.jpg',
        r'comprobantes/..\x',
        'C:/x',
      ]) {
        expect(BackupRules.isSafeEntry(bad), isFalse, reason: bad);
      }
    });

    test('comprobantes sin archivo: avisa cuántos, o nada si están todos', () {
      expect(BackupRules.missingAttachmentsNotice(0), isNull);
      expect(
        BackupRules.missingAttachmentsNotice(1),
        startsWith('1 comprobante no quedó en la copia'),
      );
      expect(
        BackupRules.missingAttachmentsNotice(3),
        startsWith('3 comprobantes no quedaron en la copia'),
      );
    });

    test('contraseña de copia cifrada', () {
      expect(BackupRules.validatePassword('corta', 'corta'), isNotNull);
      expect(
        BackupRules.validatePassword('una clave larga', 'otra clave'),
        'Las contraseñas no coinciden.',
      );
      expect(
        BackupRules.validatePassword('una clave larga', 'una clave larga'),
        isNull,
      );
    });

    test('se guardan solo las 3 copias automáticas más nuevas', () {
      expect(BackupRules.safetyCopiesToDelete(['c', 'b']), isEmpty);
      expect(BackupRules.safetyCopiesToDelete(['e', 'd', 'c', 'b', 'a']), [
        'b',
        'a',
      ]);
    });
  });

  group('Bloqueo con PIN (§40)', () {
    test('PIN válido: 4 a 6 dígitos, no obvio', () {
      for (final ok in ['2580', '19732', '845210']) {
        expect(PinRules.validate(ok), isNull, reason: ok);
      }
      for (final bad in [
        '123',
        '1234567',
        '12a4',
        '1111',
        '1234',
        '4321',
        '890123',
        '9876',
      ]) {
        expect(PinRules.validate(bad), isNotNull, reason: bad);
      }
    });

    test('la espera crece con los intentos fallidos', () {
      expect(PinRules.waitAfter(4), Duration.zero);
      expect(PinRules.waitAfter(5), const Duration(seconds: 30));
      expect(PinRules.waitAfter(6), const Duration(minutes: 1));
      expect(PinRules.waitAfter(7), const Duration(minutes: 5));
      expect(PinRules.waitAfter(8), const Duration(minutes: 15));
      expect(PinRules.waitAfter(20), const Duration(hours: 1));
    });

    test('registrar fallos y tiempo restante', () {
      final now = DateTime(2026, 11, 30, 10);
      var state = LockoutState.none;
      for (var i = 0; i < 4; i++) {
        state = PinRules.registerFailure(state, now);
      }
      expect(state.lockedUntil, isNull);
      expect(PinRules.attemptsBeforeWait(state), 1);
      state = PinRules.registerFailure(state, now);
      expect(state.failures, 5);
      expect(state.remaining(now), const Duration(seconds: 30));
      expect(
        state.remaining(now.add(const Duration(seconds: 31))),
        Duration.zero,
      );
      expect(PinRules.attemptsBeforeWait(state), 0);
    });

    test('al volver a la app se bloquea según el tiempo fuera', () {
      final left = DateTime(2026, 11, 30, 10);
      bool lock(Duration away, AutoLock setting) => PinRules.shouldLockOnReturn(
        leftAt: left,
        now: left.add(away),
        autoLock: setting,
      );
      expect(lock(Duration.zero, AutoLock.immediately), isTrue);
      expect(lock(const Duration(seconds: 59), AutoLock.oneMinute), isFalse);
      expect(lock(const Duration(minutes: 1), AutoLock.oneMinute), isTrue);
      expect(lock(const Duration(minutes: 4), AutoLock.fiveMinutes), isFalse);
      // Reloj que retrocede o salida desconocida: se bloquea.
      expect(lock(const Duration(hours: -1), AutoLock.fiveMinutes), isTrue);
      expect(
        PinRules.shouldLockOnReturn(
          leftAt: null,
          now: left,
          autoLock: AutoLock.fiveMinutes,
        ),
        isTrue,
      );
    });
  });
}

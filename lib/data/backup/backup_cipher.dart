import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../../domain/errors.dart';

/// La copia cifrada pide una contraseña.
final class BackupPasswordRequired implements Exception {
  const BackupPasswordRequired();
}

/// Una clave ya derivada de la contraseña, con la sal y las iteraciones que la
/// produjeron. La guarda el teléfono en su almacén seguro para las copias
/// automáticas (D77); la contraseña no se puede sacar de ella.
final class BackupKey {
  const BackupKey({
    required this.bytes,
    required this.salt,
    required this.iterations,
  });

  final List<int> bytes;
  final List<int> salt;
  final int iterations;
}

/// Cifrado de copias con contraseña (D45, D56): AES-256-GCM con una clave
/// derivada por PBKDF2-HMAC-SHA256, todo en el teléfono. GCM autentica el
/// contenido: una contraseña equivocada o un archivo alterado se detectan
/// siempre. La contraseña solo vive en memoria mientras se deriva la clave:
/// no se guarda ni se registra en ningún lado.
///
/// Formato: `FINZCIF1` (8 bytes) · iteraciones (4 bytes, big-endian) ·
/// sal (16) · nonce (12) · texto cifrado · MAC (16). La cabecera va como
/// dato asociado (AAD), así que tampoco se puede alterar.
final class BackupCipher {
  const BackupCipher({this.iterations = defaultIterations});

  /// Mínimo que recomienda OWASP para PBKDF2-HMAC-SHA256 (2023). Las copias
  /// guardan sus iteraciones: las anteriores (300 000) se siguen abriendo.
  static const defaultIterations = 600000;

  /// Tope al abrir: una cabecera manipulada no puede pedir miles de millones
  /// de iteraciones y dejar el teléfono pegado.
  static const maxIterations = 5000000;
  static final magic = Uint8List.fromList('FINZCIF1'.codeUnits);
  static const _headerLength = 8 + 4 + 16 + 12;
  static const _macLength = 16;

  final int iterations;

  static final _aes = AesGcm.with256bits();

  /// ¿El archivo empieza como una copia cifrada?
  static bool looksEncrypted(List<int> head) =>
      head.length >= magic.length &&
      Iterable<int>.generate(magic.length).every((i) => head[i] == magic[i]);

  /// Deriva la clave de [password] con una sal nueva.
  Future<BackupKey> deriveKey(String password) async {
    final random = Random.secure();
    final salt = Uint8List.fromList([
      for (var i = 0; i < 16; i++) random.nextInt(256),
    ]);
    final key = await _key(password, salt, iterations);
    return BackupKey(
      bytes: await key.extractBytes(),
      salt: salt,
      iterations: iterations,
    );
  }

  Future<void> encryptFile(File plain, File target, String password) async =>
      encryptFileWithKey(plain, target, await deriveKey(password));

  /// Igual que [encryptFile], con una clave ya derivada. Se puede repetir con
  /// la misma clave: cada archivo lleva su propio nonce al azar.
  Future<void> encryptFileWithKey(
    File plain,
    File target,
    BackupKey key,
  ) async {
    final nonce = _aes.newNonce();
    final header = BytesBuilder()
      ..add(magic)
      ..add((ByteData(4)..setUint32(0, key.iterations)).buffer.asUint8List())
      ..add(key.salt)
      ..add(nonce);
    final headerBytes = header.toBytes();

    final sink = target.openWrite()..add(headerBytes);
    try {
      Mac? mac;
      await sink.addStream(
        _aes.encryptStream(
          plain.openRead(),
          secretKey: SecretKey(key.bytes),
          nonce: nonce,
          aad: headerBytes,
          onMac: (m) => mac = m,
        ),
      );
      sink.add(mac!.bytes);
    } finally {
      await sink.close();
    }
  }

  /// Revisa la cabecera sin la contraseña: que sea una copia cifrada de
  /// Hoymoni completa y que se pueda abrir. Lo demás (integridad y
  /// contenido) solo se puede comprobar al descifrar: GCM lo autentica con
  /// la clave. Lanza [DomainException] si no sirve.
  static Future<void> checkHeader(File source) async {
    final length = await source.length();
    if (length < _headerLength + _macLength) throw _damaged;
    final raf = await source.open();
    try {
      final header = await raf.read(_headerLength);
      if (!looksEncrypted(header)) throw _damaged;
      _checkRounds(ByteData.sublistView(header, 8, 12).getUint32(0));
    } finally {
      await raf.close();
    }
  }

  static void _checkRounds(int rounds) {
    if (rounds < 1 || rounds > maxIterations) {
      throw const DomainException(
        'Esta copia no es compatible con esta versión de Hoymoni.',
      );
    }
  }

  /// Descifra [source] en [target] y devuelve la clave, con la que se abren
  /// los comprobantes de esa copia. Lanza [DomainException] si la contraseña
  /// no es correcta o el archivo está dañado; en ese caso [target] no queda en
  /// disco.
  Future<BackupKey> decryptFile(File source, File target, String password) =>
      _decrypt(source, target, (salt, rounds) async {
        final key = await _key(password, salt, rounds);
        return BackupKey(
          bytes: await key.extractBytes(),
          salt: salt,
          iterations: rounds,
        );
      });

  /// Igual que [decryptFile], con una clave ya derivada.
  Future<void> decryptFileWithKey(File source, File target, BackupKey key) =>
      _decrypt(source, target, (_, _) async => key);

  Future<BackupKey> _decrypt(
    File source,
    File target,
    Future<BackupKey> Function(Uint8List salt, int rounds) keyFor,
  ) async {
    final length = await source.length();
    if (length < _headerLength + _macLength) throw _damaged;
    final raf = await source.open();
    final Uint8List header;
    final Uint8List macBytes;
    try {
      header = await raf.read(_headerLength);
      await raf.setPosition(length - _macLength);
      macBytes = await raf.read(_macLength);
    } finally {
      await raf.close();
    }
    if (!looksEncrypted(header)) throw _damaged;
    final rounds = ByteData.sublistView(header, 8, 12).getUint32(0);
    _checkRounds(rounds);
    final salt = header.sublist(12, 28);
    final nonce = header.sublist(28, 40);
    final key = await keyFor(salt, rounds);

    final out = await target.open(mode: FileMode.write);
    var ok = false;
    try {
      await for (final chunk in _aes.decryptStream(
        source.openRead(_headerLength, length - _macLength),
        secretKey: SecretKey(key.bytes),
        nonce: nonce,
        aad: header,
        mac: Mac(macBytes),
      )) {
        await out.writeFrom(chunk);
      }
      ok = true;
    } on SecretBoxAuthenticationError {
      throw const DomainException(
        'La contraseña no es correcta, o el archivo de la copia está dañado.',
      );
    } finally {
      await out.close();
      // Nada descifrado queda en disco si la copia no se autenticó.
      if (!ok && target.existsSync()) await target.delete();
    }
    return key;
  }

  static const _damaged = DomainException(
    'El archivo de la copia cifrada está incompleto o dañado.',
  );

  static Future<SecretKey> _key(String password, List<int> salt, int rounds) =>
      Pbkdf2.hmacSha256(
        iterations: rounds,
        bits: 256,
      ).deriveKeyFromPassword(password: password, nonce: salt);
}

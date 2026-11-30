import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

/// Guarda el PIN como huella PBKDF2-HMAC-SHA256 con sal aleatoria; el PIN
/// nunca se guarda tal cual. Formato: `pbkdf2-sha256$iteraciones$sal$huella`
/// (sal y huella en base64), para poder subir las iteraciones más adelante
/// sin invalidar los PIN existentes.
final class PinHasher {
  const PinHasher({this.iterations = defaultIterations});

  static const defaultIterations = 120000;
  static const _scheme = 'pbkdf2-sha256';

  final int iterations;

  Future<String> hash(String pin) async {
    final random = Random.secure();
    final salt = [for (var i = 0; i < 16; i++) random.nextInt(256)];
    final digest = await _derive(pin, salt, iterations);
    return [
      _scheme,
      '$iterations',
      base64Encode(salt),
      base64Encode(digest),
    ].join(r'$');
  }

  Future<bool> verify(String pin, String stored) async {
    final parts = stored.split(r'$');
    if (parts.length != 4 || parts[0] != _scheme) return false;
    final rounds = int.tryParse(parts[1]);
    if (rounds == null || rounds < 1) return false;
    final List<int> salt;
    final List<int> expected;
    try {
      salt = base64Decode(parts[2]);
      expected = base64Decode(parts[3]);
    } on FormatException {
      return false;
    }
    final actual = await _derive(pin, salt, rounds);
    return constantTimeEquals(actual, expected);
  }

  static Future<List<int>> _derive(
    String pin,
    List<int> salt,
    int rounds,
  ) async {
    final key = await Pbkdf2.hmacSha256(
      iterations: rounds,
      bits: 256,
    ).deriveKeyFromPassword(password: pin, nonce: salt);
    return key.extractBytes();
  }

  /// Compara sin cortar en la primera diferencia (no revela por tiempos
  /// cuántos bytes coinciden).
  static bool constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

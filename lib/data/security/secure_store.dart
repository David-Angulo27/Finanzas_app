import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Almacén clave-valor cifrado del teléfono. Las pruebas usan uno en
/// memoria.
abstract interface class SecureStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);

  /// Borra todo lo guardado (borrar todos los datos, D60).
  Future<void> deleteAll();
}

/// En Android cifra con una clave del Keystore (AES-GCM). Si Android pierde
/// la clave (por ejemplo, tras restaurar el teléfono), el almacén se vacía:
/// el bloqueo queda desactivado, pero los datos financieros no se tocan.
/// Estos archivos se excluyen del respaldo automático de Android (D46).
final class FlutterSecureStore implements SecureStore {
  const FlutterSecureStore();

  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<void> deleteAll() => _storage.deleteAll();
}

/// Almacén en memoria (pruebas).
final class MemorySecureStore implements SecureStore {
  MemorySecureStore([Map<String, String>? initial]) : values = {...?initial};

  final Map<String, String> values;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);

  @override
  Future<void> deleteAll() async => values.clear();
}

import 'package:uuid/uuid.dart';

const _uuid = Uuid();

/// Genera identificadores para las entidades.
///
/// Se usan UUID v7 (ordenados por tiempo) en lugar de enteros autoincrementales
/// para que en el futuro se puedan sincronizar datos entre dispositivos sin
/// colisiones, manteniendo un orden útil para los índices.
String newId() => _uuid.v7();

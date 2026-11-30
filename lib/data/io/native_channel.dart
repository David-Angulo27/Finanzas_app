import 'package:flutter/services.dart';

import '../../domain/errors.dart';

/// Llama al lado nativo de la app (canales propios `finanzas/*`). Si esta
/// plataforma todavía no lo tiene (p. ej. una versión de iOS sin probar), el
/// usuario ve un mensaje claro en vez de un error técnico.
Future<T?> callNative<T>(
  MethodChannel channel,
  String method, [
  Object? arguments,
]) async {
  try {
    return await channel.invokeMethod<T>(method, arguments);
  } on MissingPluginException {
    throw const DomainException(
      'Esta función todavía no está disponible en este teléfono.',
    );
  }
}

/// Como [callNative], para respuestas con forma de mapa.
Future<Map<String, Object?>?> callNativeMap(
  MethodChannel channel,
  String method, [
  Object? arguments,
]) async {
  final result = await callNative<Map<Object?, Object?>>(
    channel,
    method,
    arguments,
  );
  return result?.cast<String, Object?>();
}

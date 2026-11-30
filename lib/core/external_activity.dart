import 'clock.dart';

/// Lleva la cuenta de las pantallas del sistema que la app abre a propósito
/// (selector de archivos, cámara, "Compartir", huella). Al volver de ellas la
/// app no debe pedir el PIN: el usuario nunca la dejó.
final class ExternalActivity {
  ExternalActivity(this._clock);

  final Clock _clock;
  int _active = 0;
  DateTime? _endedAt;

  /// Margen tras cerrar la pantalla externa: Android puede avisar del
  /// regreso a la app un poco después de entregar el resultado.
  static const grace = Duration(seconds: 5);

  Future<T> run<T>(Future<T> Function() action) async {
    _active++;
    try {
      return await action();
    } finally {
      _active--;
      _endedAt = _clock.now();
    }
  }

  /// Hay una pantalla externa abierta o se cerró hace muy poco.
  bool get isActiveOrRecent {
    if (_active > 0) return true;
    final ended = _endedAt;
    return ended != null && _clock.now().difference(ended) < grace;
  }
}

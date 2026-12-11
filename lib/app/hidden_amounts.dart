import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'di.dart';

final hiddenAmountsProvider = NotifierProvider<HiddenAmounts, bool>(
  HiddenAmounts.new,
);

/// El ojo de la tarjeta del saldo. Vive fuera del widget porque la lista del
/// inicio destruye la tarjeta al desplazarse: si el estado fuera local, al
/// volver arriba las cifras reaparecían. Se guarda en el almacenamiento seguro
/// para que siga oculto al reabrir la app.
final class HiddenAmounts extends Notifier<bool> {
  /// Si el usuario tocó el ojo antes de que terminara la lectura inicial, su
  /// elección manda sobre el valor guardado.
  bool _touched = false;

  /// Termina cuando ya se sabe si están ocultas.
  Future<void> get loaded => _loading;
  late Future<void> _loading;

  @override
  bool build() {
    _loading = _load();
    return false;
  }

  Future<void> _load() async {
    final bool hidden;
    try {
      hidden = await ref.read(securityRepositoryProvider).hideAmounts();
    } on Object {
      return; // Almacén ilegible: se queda visible, como antes.
    }
    if (ref.mounted && !_touched) state = hidden;
  }

  Future<void> toggle() async {
    _touched = true;
    final hidden = state = !state;
    try {
      await ref.read(securityRepositoryProvider).setHideAmounts(hidden: hidden);
    } on Object {
      // No se pudo guardar: en esta sesión se respeta igual.
    }
  }
}

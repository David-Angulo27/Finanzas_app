import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Movimientos detectados que el avatar ya anunció, o que ya se vieron en la
/// bandeja (D81): saluda una sola vez por cada uno. No se guarda: al abrir la
/// app de nuevo, vuelve a avisar de lo que siga pendiente.
final announcedCapturesProvider = Provider<Set<String>>((_) => {});

/// La presentación de "Movimientos detectados" en Inicio en esta sesión
/// (D97). Una vez que sale, se queda hasta que la cierre o lleguen
/// movimientos, aunque con ella se complete el máximo de veces.
final class HomeIntroSession {
  /// Ya salió (y se contó) en esta sesión.
  bool shown = false;

  /// La tocó, la cerró o llegaron movimientos: no vuelve en esta sesión.
  bool over = false;
}

final homeIntroSessionProvider = Provider<HomeIntroSession>(
  (_) => HomeIntroSession(),
);

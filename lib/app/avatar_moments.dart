import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Movimientos detectados que el avatar ya anunció, o que ya se vieron en la
/// bandeja (D81): saluda una sola vez por cada uno. No se guarda: al abrir la
/// app de nuevo, vuelve a avisar de lo que siga pendiente.
final announcedCapturesProvider = Provider<Set<String>>((_) => {});

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Si la animación de entrada (D64) tapa la app. Deja de taparla en cuanto
/// empieza a desvanecerse.
final introShowingProvider = NotifierProvider<IntroShowing, bool>(
  IntroShowing.new,
);

final class IntroShowing extends Notifier<bool> {
  @override
  bool build() => false;

  void set({required bool showing}) => state = showing;
}

/// La entrada de la tarjeta del saldo (conteo y flecha, D62) se ve una sola
/// vez, al abrir la app. Vive fuera del widget porque la lista del inicio lo
/// destruye al desplazarse.
final homeEntranceProvider = Provider<HomeEntrance>((_) => HomeEntrance());

final class HomeEntrance {
  bool played = false;
}

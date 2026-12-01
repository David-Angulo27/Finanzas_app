import 'package:flutter_test/flutter_test.dart';

/// Deja terminar las tareas de fondo de la app (sincronización de
/// notificaciones): la espera que agrupa cambios (reloj simulado) y las
/// consultas a SQLite que hace por detrás, que con el reloj simulado de las
/// pruebas de widgets no avanzan solas. Sin esto, una prueba que falla puede
/// quedarse colgada al cerrar la base de datos.
Future<void> settleBackgroundTasks(WidgetTester tester) async {
  Future<void> realWait() => tester.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 300)),
  );
  await realWait();
  await tester.pump(const Duration(seconds: 3));
  // Cada consulta pendiente avanza un paso por vuelta (E/S real + cuadro);
  // no depender de cuántos cuadros queden animándose.
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
  await tester.pumpAndSettle();
}

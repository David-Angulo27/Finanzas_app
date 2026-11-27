/// Fuente de la hora actual. Se inyecta para que las pruebas puedan fijar la
/// fecha (cuotas, recurrentes y presupuestos dependen de "hoy").
abstract interface class Clock {
  DateTime now();
}

final class SystemClock implements Clock {
  const SystemClock();

  @override
  DateTime now() => DateTime.now();
}

final class FixedClock implements Clock {
  const FixedClock(this.fixed);

  final DateTime fixed;

  @override
  DateTime now() => fixed;
}

/// Bloqueo de la app (§40): PIN, intentos fallidos y bloqueo al volver.
/// Dart puro; el almacenamiento seguro y la biometría están en
/// `lib/data/security/`.
library;

/// Cuándo se vuelve a pedir el PIN tras salir de la app.
enum AutoLock {
  immediately(Duration.zero, 'Inmediatamente'),
  oneMinute(Duration(minutes: 1), 'Después de 1 minuto'),
  fiveMinutes(Duration(minutes: 5), 'Después de 5 minutos');

  const AutoLock(this.delay, this.label);

  final Duration delay;
  final String label;

  static AutoLock byName(String? name) =>
      values.firstWhere((v) => v.name == name, orElse: () => immediately);
}

/// Ajustes de seguridad. Son del teléfono, no de los datos: se guardan en el
/// almacenamiento seguro de Android y no viajan en las copias de seguridad.
final class SecuritySettings {
  const SecuritySettings({
    this.pinLength,
    this.biometricsEnabled = false,
    this.autoLock = AutoLock.immediately,
    this.hideContent = false,
  });

  /// Largo del PIN configurado, o `null` si no hay bloqueo.
  final int? pinLength;
  final bool biometricsEnabled;
  final AutoLock autoLock;

  /// Ocultar el contenido en "apps recientes" y bloquear capturas.
  final bool hideContent;

  bool get pinEnabled => pinLength != null;
}

/// Intentos fallidos seguidos y hasta cuándo hay que esperar. Se guarda para
/// que cerrar y abrir la app no reinicie la espera.
final class LockoutState {
  const LockoutState({this.failures = 0, this.lockedUntil});

  static const none = LockoutState();

  final int failures;
  final DateTime? lockedUntil;

  /// Tiempo que falta para poder intentar de nuevo (cero si ya se puede).
  Duration remaining(DateTime now) {
    final until = lockedUntil;
    if (until == null || !until.isAfter(now)) return Duration.zero;
    return until.difference(now);
  }
}

abstract final class PinRules {
  static const minLength = 4;
  static const maxLength = 6;

  /// Intentos permitidos antes de empezar a esperar.
  static const freeAttempts = 5;

  /// Error del PIN nuevo, o `null` si sirve. Se rechazan los PIN que
  /// cualquiera probaría primero (todos iguales o consecutivos).
  static String? validate(String pin) {
    if (!RegExp(r'^\d+$').hasMatch(pin)) return 'Usa solo números.';
    if (pin.length < minLength || pin.length > maxLength) {
      return 'El PIN debe tener entre $minLength y $maxLength dígitos.';
    }
    final digits = [for (final c in pin.codeUnits) c - 48];
    if (digits.every((d) => d == digits.first)) {
      return 'No uses el mismo número repetido.';
    }
    bool steps(int delta) {
      for (var i = 1; i < digits.length; i++) {
        if ((digits[i] - digits[i - 1]) % 10 != delta % 10) return false;
      }
      return true;
    }

    if (steps(1) || steps(-1)) return 'No uses números consecutivos.';
    return null;
  }

  /// Espera tras [failures] intentos fallidos seguidos: ninguna en los
  /// primeros [freeAttempts]; luego 30 s, 1 min, 5 min, 15 min y 1 h.
  static Duration waitAfter(int failures) {
    if (failures < freeAttempts) return Duration.zero;
    return switch (failures - freeAttempts) {
      0 => const Duration(seconds: 30),
      1 => const Duration(minutes: 1),
      2 => const Duration(minutes: 5),
      3 => const Duration(minutes: 15),
      _ => const Duration(hours: 1),
    };
  }

  /// Estado tras un intento fallido en [now].
  static LockoutState registerFailure(LockoutState state, DateTime now) {
    final failures = state.failures + 1;
    final wait = waitAfter(failures);
    return LockoutState(
      failures: failures,
      lockedUntil: wait == Duration.zero ? null : now.add(wait),
    );
  }

  /// Intentos que quedan antes de la primera espera (0 si ya hay esperas).
  static int attemptsBeforeWait(LockoutState state) =>
      (freeAttempts - state.failures).clamp(0, freeAttempts);

  /// Al volver a la app: ¿hay que pedir el PIN? Si no se sabe cuándo salió,
  /// se bloquea (lo más seguro). Un reloj que retrocede también bloquea.
  static bool shouldLockOnReturn({
    required DateTime? leftAt,
    required DateTime now,
    required AutoLock autoLock,
  }) {
    if (leftAt == null) return true;
    final away = now.difference(leftAt);
    if (away.isNegative) return true;
    return away >= autoLock.delay;
  }
}

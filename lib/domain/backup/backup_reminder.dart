/// Cuándo recordar en Inicio que hay que hacer una copia de seguridad.
///
/// Los datos viven solo en el teléfono: si se pierde o se borra la app, la
/// copia es lo único que los recupera. Dart puro.
library;

/// Por qué se recuerda (cambia el texto del aviso).
enum BackupReminderReason {
  /// Hay datos registrados y nunca se ha hecho una copia en este teléfono.
  neverBackedUp,

  /// La última copia tiene más de [BackupReminder.maxAge].
  outdated,
}

abstract final class BackupReminder {
  /// Antigüedad a partir de la cual una copia se considera vieja.
  static const maxAge = Duration(days: 7);

  /// Cuánto se oculta el aviso al tocar "Más tarde".
  static const snooze = Duration(days: 7);

  /// Movimientos registrados antes de pedir la primera copia: con menos,
  /// no hay casi nada que perder y el aviso solo estorbaría al empezar.
  static const minMovementsForFirst = 10;

  /// ¿Hay algo que valga la pena guardar en una copia?
  static bool isWorthIt({
    required int movementCount,
    required DateTime? lastBackup,
  }) =>
      movementCount > 0 &&
      (lastBackup != null || movementCount >= minMovementsForFirst);

  /// `null` si no hay que recordar nada.
  ///
  /// - Sin movimientos, nunca (no hay nada que proteger).
  /// - Si el usuario lo pospuso, no antes de [snoozedUntil].
  /// - Sin ninguna copia, desde [minMovementsForFirst] movimientos.
  /// - Con copia, cuando tiene [maxAge] o más.
  static BackupReminderReason? due({
    required int movementCount,
    required DateTime? lastBackup,
    required DateTime? snoozedUntil,
    required DateTime now,
  }) {
    if (!isWorthIt(movementCount: movementCount, lastBackup: lastBackup)) {
      return null;
    }
    if (snoozedUntil != null && now.isBefore(snoozedUntil)) return null;
    if (lastBackup == null) return BackupReminderReason.neverBackedUp;
    return now.difference(lastBackup) >= maxAge
        ? BackupReminderReason.outdated
        : null;
  }
}

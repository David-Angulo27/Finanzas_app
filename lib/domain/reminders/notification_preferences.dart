/// Qué notificaciones quiere el usuario (D66). El interruptor general está en
/// su perfil (`UserProfile.notificationsEnabled`).
///
/// Apagar una notificación no apaga la captura automática.
final class NotificationPreferences {
  const NotificationPreferences({
    this.sms = true,
    this.wallet = true,
    this.matches = true,
    this.recurring = true,
    this.backup = true,
    this.other = true,
    this.backupWeekday = DateTime.sunday,
    this.backupMinute = 19 * 60,
  });

  /// Movimientos detectados, según por dónde llegaron.
  final bool sms;
  final bool wallet;

  /// Posibles recurrentes y posibles duplicados.
  final bool matches;

  /// Recurrentes por confirmar.
  final bool recurring;

  /// Recordatorio semanal de copia de seguridad.
  final bool backup;

  /// Todo lo demás: pagos de tarjetas y presupuestos.
  final bool other;

  /// 1 = lunes … 7 = domingo, y el minuto del día.
  final int backupWeekday;
  final int backupMinute;

  /// El próximo recordatorio de copia, siempre después de [now].
  DateTime nextBackupReminder(DateTime now) {
    final days = (backupWeekday - now.weekday) % 7;
    DateTime at(int days) => DateTime(
      now.year,
      now.month,
      now.day + days,
      backupMinute ~/ 60,
      backupMinute % 60,
    );
    final next = at(days);
    return next.isAfter(now) ? next : at(days + 7);
  }

  NotificationPreferences copyWith({
    bool? sms,
    bool? wallet,
    bool? matches,
    bool? recurring,
    bool? backup,
    bool? other,
    int? backupWeekday,
    int? backupMinute,
  }) => NotificationPreferences(
    sms: sms ?? this.sms,
    wallet: wallet ?? this.wallet,
    matches: matches ?? this.matches,
    recurring: recurring ?? this.recurring,
    backup: backup ?? this.backup,
    other: other ?? this.other,
    backupWeekday: backupWeekday ?? this.backupWeekday,
    backupMinute: backupMinute ?? this.backupMinute,
  );
}

abstract interface class NotificationPreferencesRepository {
  Stream<NotificationPreferences> watch();

  Future<void> save(NotificationPreferences preferences);
}

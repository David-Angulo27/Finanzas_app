/// Copias automáticas en el Google Drive de la persona (D77): cada cuánto,
/// cuántas se guardan y cuándo avisar. Dart puro.
library;

import '../errors.dart';

enum DriveFrequency {
  daily('Cada día', 1),
  weekly('Cada semana', 7);

  const DriveFrequency(this.label, this.days);

  final String label;
  final int days;
}

/// Por qué no se pudo usar Drive.
enum DriveProblem {
  offline('No hay conexión a internet. Inténtalo otra vez cuando vuelva.'),
  notAllowed(
    'Hoymoni ya no tiene permiso para guardar en tu Google Drive. Toca '
    '"Hacer una copia ahora" para darlo otra vez.',
  ),
  storageFull(
    'Tu Google Drive no tiene espacio. Libera espacio para que las copias '
    'sigan.',
  ),
  cancelled('No se dio el permiso de Google Drive.'),
  unavailable(
    'Google Drive no está disponible en este momento. Inténtalo más tarde.',
  ),
  nothingToSave('Todavía no hay movimientos para guardar en una copia.'),
  noKey(
    'Se perdió la clave guardada en este teléfono. Desactiva las copias y '
    'vuelve a activarlas.',
  ),
  failed('No se pudo hacer la copia. Inténtalo otra vez.');

  const DriveProblem(this.message);

  final String message;

  static DriveProblem? byName(String? name) => values.asNameMap()[name];

  /// Puede arreglarse solo al rato.
  bool get isTemporary =>
      this == offline || this == unavailable || this == failed;

  /// No se arregla sin que la persona haga algo: se avisa la primera vez.
  bool get needsPerson =>
      this == notAllowed || this == storageFull || this == noKey;
}

final class DriveException extends DomainException {
  DriveException(this.problem) : super(problem.message);

  final DriveProblem problem;
}

/// Los ajustes y el resultado de las últimas copias. Son de este teléfono:
/// no van en la base de datos ni viajan en las copias.
final class DriveBackupState {
  const DriveBackupState({
    this.isEnabled = false,
    this.frequency = DriveFrequency.weekly,
    this.wifiOnly = true,
    this.email,
    this.lastSuccessAt,
    this.failures = 0,
    this.lastProblem,
  });

  final bool isEnabled;
  final DriveFrequency frequency;
  final bool wifiOnly;

  /// La cuenta de Google donde se guardan.
  final String? email;
  final DateTime? lastSuccessAt;

  /// Intentos fallidos seguidos desde la última copia correcta.
  final int failures;
  final DriveProblem? lastProblem;

  /// Hay que avisar: falló varias veces seguidas, o necesita a la persona.
  bool get needsAttention =>
      isEnabled &&
      (failures >= DriveBackupRules.failuresToWarn ||
          (failures > 0 && (lastProblem?.needsPerson ?? false)));
}

/// Una copia guardada en Drive.
final class DriveCopy {
  const DriveCopy({
    required this.id,
    required this.name,
    required this.size,
    required this.createdAt,
  });

  final String id;
  final String name;
  final int size;
  final DateTime createdAt;
}

abstract final class DriveBackupRules {
  /// El único permiso que se pide: la carpeta oculta de la propia app. Con
  /// él no se puede ver ningún otro archivo del Drive.
  static const scope = 'https://www.googleapis.com/auth/drive.appdata';

  static const copiesKept = 5;
  static const failuresToWarn = 3;

  /// Las que sobran, de la más vieja a la más nueva.
  static List<DriveCopy> toDelete(Iterable<DriveCopy> copies) {
    final sorted = [...copies]
      ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
    return sorted.length <= copiesKept
        ? const []
        : sorted.sublist(0, sorted.length - copiesKept);
  }

  /// Ya pasó un día más de lo previsto: el teléfono no la hizo a tiempo.
  static bool isOverdue(DriveBackupState state, DateTime now) {
    if (!state.isEnabled) return false;
    final last = state.lastSuccessAt;
    return last == null ||
        now.difference(last) > Duration(days: state.frequency.days + 1);
  }

  /// Las copias van al día: no hace falta recordar que haga una a mano.
  static bool isCovered(DriveBackupState state, DateTime now) =>
      state.isEnabled && !state.needsAttention && !isOverdue(state, now);
}

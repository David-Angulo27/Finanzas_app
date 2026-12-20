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
    this.includeAttachments = true,
    this.usedBytes,
    this.pendingAttachments = 0,
    this.attachmentsProblem,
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

  /// Guardar también los comprobantes (D84).
  final bool includeAttachments;

  /// Lo que ocupan en Drive todas las copias y los comprobantes, la última vez
  /// que se miró.
  final int? usedBytes;

  /// Comprobantes que todavía no están en Drive, y por qué.
  final int pendingAttachments;
  final DriveProblem? attachmentsProblem;

  DriveBackupState copyWith({
    DriveFrequency? frequency,
    bool? wifiOnly,
    bool? includeAttachments,
    DateTime? lastSuccessAt,
    int? failures,
    DriveProblem? Function()? lastProblem,
    int? usedBytes,
    int? pendingAttachments,
    DriveProblem? Function()? attachmentsProblem,
  }) => DriveBackupState(
    isEnabled: isEnabled,
    frequency: frequency ?? this.frequency,
    wifiOnly: wifiOnly ?? this.wifiOnly,
    email: email,
    lastSuccessAt: lastSuccessAt ?? this.lastSuccessAt,
    failures: failures ?? this.failures,
    lastProblem: lastProblem == null ? this.lastProblem : lastProblem(),
    includeAttachments: includeAttachments ?? this.includeAttachments,
    usedBytes: usedBytes ?? this.usedBytes,
    pendingAttachments: pendingAttachments ?? this.pendingAttachments,
    attachmentsProblem: attachmentsProblem == null
        ? this.attachmentsProblem
        : attachmentsProblem(),
  );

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

  /// Con la app cerrada, Android da unos 10 minutos: lo que no alcance a
  /// subir queda para la próxima vez.
  static const backgroundTime = Duration(minutes: 6);

  /// Si la copia de los datos es así de reciente, un reintento solo sube los
  /// comprobantes que faltan: otra copia igual sacaría una más vieja.
  static const recentCopy = Duration(hours: 12);

  /// Un comprobante recién subido puede ser de una copia que aún no termina.
  static const attachmentGrace = Duration(days: 2);

  static const _attachmentPrefix = 'hoymoni-comprobante-';

  /// Nombre en Drive del comprobante [fileName], cifrado con la clave que
  /// identifica [keyTag]. Con otra clave es otro archivo.
  static String attachmentName(String fileName, String keyTag) {
    final dot = fileName.indexOf('.');
    final id = dot < 0 ? fileName : fileName.substring(0, dot);
    return '$_attachmentPrefix$id.$keyTag';
  }

  static bool isAttachment(DriveCopy copy) =>
      copy.name.startsWith(_attachmentPrefix);

  /// Los comprobantes de Drive que ya no usa ninguna copia. [uses]: qué
  /// comprobantes usa cada copia, por el nombre de la copia; si falta alguna
  /// de [copies], no se sabe y no se borra nada.
  static List<DriveCopy> unusedAttachments({
    required Iterable<DriveCopy> attachments,
    required Iterable<DriveCopy> copies,
    required Map<String, Set<String>> uses,
    required DateTime now,
  }) {
    if (!copies.every((c) => uses.containsKey(c.name))) return const [];
    final used = {for (final c in copies) ...uses[c.name]!};
    return [
      for (final a in attachments)
        if (!used.contains(a.name) &&
            now.difference(a.createdAt) > attachmentGrace)
          a,
    ];
  }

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

/// Copias de seguridad (§36): qué contiene una copia y cuándo se puede
/// restaurar. Dart puro; la lectura y escritura de archivos está en
/// `lib/data/backup/`.
library;

/// Un archivo dentro de la copia, con su tamaño y huella SHA-256 para
/// detectar daños o cambios.
final class BackupFileEntry {
  const BackupFileEntry({
    required this.path,
    required this.size,
    required this.sha256,
  });

  factory BackupFileEntry.fromJson(Map<String, Object?> json) =>
      BackupFileEntry(
        path: json['path']! as String,
        size: json['size']! as int,
        sha256: json['sha256']! as String,
      );

  /// Ruta dentro de la copia (`finanzas.sqlite`, `comprobantes/…`).
  final String path;
  final int size;
  final String sha256;

  Map<String, Object?> toJson() => {
    'path': path,
    'size': size,
    'sha256': sha256,
  };
}

/// Descripción de una copia (`manifest.json`).
final class BackupManifest {
  const BackupManifest({
    required this.formatVersion,
    required this.schemaVersion,
    required this.createdAt,
    required this.database,
    required this.attachments,
    required this.counts,
    this.outside = const [],
    this.outsideInDrive = false,
  });

  /// Lee el manifiesto. Lanza [FormatException] si no es de esta app o está
  /// incompleto.
  factory BackupManifest.fromJson(Map<String, Object?> json) {
    if (json['format'] != format) {
      throw const FormatException('No es una copia de Hoymoni');
    }
    try {
      return BackupManifest(
        formatVersion: json['formatVersion']! as int,
        schemaVersion: json['schemaVersion']! as int,
        createdAt: DateTime.parse(json['createdAt']! as String),
        database: BackupFileEntry.fromJson(
          (json['database']! as Map).cast<String, Object?>(),
        ),
        attachments: [
          for (final a in json['attachments']! as List)
            BackupFileEntry.fromJson((a as Map).cast<String, Object?>()),
        ],
        counts: Map<String, int>.from(json['counts']! as Map),
        outside: [
          for (final a in json['outside'] as List? ?? const [])
            BackupFileEntry.fromJson((a as Map).cast<String, Object?>()),
        ],
        outsideInDrive: json['outsideInDrive'] == true,
      );
    } on FormatException {
      rethrow;
    } on Object {
      throw const FormatException('El manifiesto de la copia está incompleto');
    }
  }

  static const format = 'finanzas-respaldo';

  /// Versión del formato del archivo de copia (no del esquema de datos).
  /// La 2 puede traer comprobantes por fuera ([outside], D84): una app que no
  /// la conoce no debe restaurarla, porque borraría los del teléfono.
  static const currentFormatVersion = 2;

  /// La que le toca a una copia, para que una app anterior abra las que
  /// entiende.
  static int formatVersionFor({required bool hasOutside}) => hasOutside ? 2 : 1;

  static const databasePath = 'finanzas.sqlite';
  static const attachmentsFolder = 'comprobantes';
  static const manifestPath = 'manifest.json';

  final int formatVersion;

  /// Versión del esquema de la base de datos copiada.
  final int schemaVersion;

  /// Momento de la copia (UTC).
  final DateTime createdAt;
  final BackupFileEntry database;
  final List<BackupFileEntry> attachments;

  /// Comprobantes que existían al hacer la copia y no van dentro.
  final List<BackupFileEntry> outside;

  /// Los de [outside] están en la misma carpeta de Drive, cifrados uno a uno
  /// con la misma clave.
  final bool outsideInDrive;

  /// Cantidad de registros por tipo (ver [BackupCounts]), para mostrar qué
  /// trae la copia antes de restaurarla.
  final Map<String, int> counts;

  Map<String, Object?> toJson() => {
    'format': format,
    'formatVersion': formatVersion,
    'schemaVersion': schemaVersion,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'database': database.toJson(),
    'attachments': [for (final a in attachments) a.toJson()],
    'counts': counts,
    if (outside.isNotEmpty) ...{
      'outside': [for (final a in outside) a.toJson()],
      'outsideInDrive': outsideInDrive,
    },
  };
}

/// Tipos de registro que se cuentan en una copia, con su nombre visible.
abstract final class BackupCounts {
  static const accounts = 'accounts';
  static const debitCards = 'debitCards';
  static const cards = 'cards';
  static const loans = 'loans';
  static const transactions = 'transactions';
  static const categories = 'categories';
  static const people = 'people';
  static const debts = 'debts';
  static const budgets = 'budgets';
  static const recurring = 'recurring';
  static const attachments = 'attachments';

  static const labels = {
    accounts: 'Cuentas',
    debitCards: 'Tarjetas débito',
    cards: 'Tarjetas de crédito',
    loans: 'Préstamos',
    transactions: 'Movimientos',
    categories: 'Categorías',
    people: 'Personas',
    debts: 'Deudas con personas',
    budgets: 'Presupuestos',
    recurring: 'Recurrentes',
    attachments: 'Comprobantes',
  };
}

/// Algo encontrado al validar una copia. Si es [blocking], la copia no se
/// puede restaurar; si no, es solo un aviso.
final class BackupProblem {
  const BackupProblem.blocking(this.message) : blocking = true;
  const BackupProblem.warning(this.message) : blocking = false;

  final String message;
  final bool blocking;

  @override
  String toString() => message;
}

/// Lo hallado en un archivo de la copia: tamaño y huella reales.
typedef FoundFile = ({int size, String sha256});

abstract final class BackupRules {
  /// Copias automáticas que se guardan antes de restaurar.
  static const safetyCopiesKept = 3;

  /// Contraseña mínima de una copia cifrada.
  static const minPasswordLength = 8;

  static const _newerApp = BackupProblem.blocking(
    'La copia se creó con una versión más nueva de la app. Actualiza la app '
    'para restaurarla.',
  );

  /// La copia es de un formato y un esquema que esta versión de la app
  /// entiende.
  static List<BackupProblem> checkManifest(
    BackupManifest manifest, {
    required int currentSchemaVersion,
  }) => [
    if (manifest.formatVersion > BackupManifest.currentFormatVersion)
      _newerApp
    else
      ...checkSchema(manifest.schemaVersion, currentSchemaVersion),
  ];

  /// Una copia de un esquema más nuevo no se puede abrir (no hay migración
  /// hacia atrás); una más antigua se actualiza al restaurarla.
  static List<BackupProblem> checkSchema(int schemaVersion, int current) => [
    if (schemaVersion < 1)
      const BackupProblem.blocking('El archivo no contiene datos de Hoymoni.')
    else if (schemaVersion > current)
      _newerApp,
  ];

  /// Compara los archivos encontrados con los del manifiesto. Una base de
  /// datos faltante o alterada impide restaurar; un comprobante dañado o
  /// faltante es un aviso (el movimiento se restaura sin ese archivo).
  static List<BackupProblem> checkFiles(
    BackupManifest manifest,
    Map<String, FoundFile> found,
  ) {
    bool matches(BackupFileEntry e) {
      final f = found[e.path];
      return f != null && f.size == e.size && f.sha256 == e.sha256;
    }

    final damaged = manifest.attachments.where((a) => !matches(a)).length;
    return [
      if (!found.containsKey(manifest.database.path))
        const BackupProblem.blocking('A la copia le falta la base de datos.')
      else if (!matches(manifest.database))
        const BackupProblem.blocking(
          'La base de datos de la copia está dañada o fue modificada.',
        ),
      if (damaged > 0)
        BackupProblem.warning(
          damaged == 1
              ? '1 comprobante de la copia está dañado o falta; el '
                    'movimiento se restaurará sin ese archivo.'
              : '$damaged comprobantes de la copia están dañados o faltan; '
                    'los movimientos se restaurarán sin esos archivos.',
        ),
    ];
  }

  /// Resultado de revisar la base de datos de la copia ya abierta.
  static List<BackupProblem> checkDatabase({
    required bool integrityOk,
    required int foreignKeyViolations,
    required int attachmentsWithoutFile,
  }) => [
    if (!integrityOk)
      const BackupProblem.blocking('La base de datos de la copia está dañada.'),
    if (foreignKeyViolations > 0)
      BackupProblem.blocking(
        'La copia tiene $foreignKeyViolations '
        '${foreignKeyViolations == 1 ? 'relación rota' : 'relaciones rotas'} '
        'entre registros.',
      ),
    if (attachmentsWithoutFile > 0)
      BackupProblem.warning(
        attachmentsWithoutFile == 1
            ? '1 comprobante no viene en la copia ni está en este teléfono; '
                  'el movimiento se restaurará sin ese archivo.'
            : '$attachmentsWithoutFile comprobantes no vienen en la copia ni '
                  'están en este teléfono; los movimientos se restaurarán sin '
                  'esos archivos.',
      ),
  ];

  /// Aviso al crear una copia si [missing] comprobantes ya no tienen su
  /// archivo en el teléfono, o `null` si están todos. La copia sirve igual:
  /// lo que falta es el archivo, no el movimiento.
  static String? missingAttachmentsNotice(int missing) => switch (missing) {
    <= 0 => null,
    1 =>
      '1 comprobante no quedó en la copia porque su archivo ya no está en '
          'este teléfono. El movimiento sí quedó.',
    _ =>
      '$missing comprobantes no quedaron en la copia porque sus archivos ya '
          'no están en este teléfono. Los movimientos sí quedaron.',
  };

  static bool canRestore(Iterable<BackupProblem> problems) =>
      !problems.any((p) => p.blocking);

  /// Una ruta dentro de la copia es segura de extraer: solo el manifiesto, la
  /// base de datos o un archivo directo de la carpeta de comprobantes, sin
  /// `..` ni rutas absolutas. Evita que un archivo manipulado escriba fuera
  /// de la carpeta de trabajo.
  static bool isSafeEntry(String path) {
    if (path == BackupManifest.databasePath ||
        path == BackupManifest.manifestPath) {
      return true;
    }
    final parts = path.split('/');
    return parts.length == 2 &&
        parts[0] == BackupManifest.attachmentsFolder &&
        isSafeFileName(parts[1]);
  }

  /// Nombre de archivo simple (sin carpetas ni nombres especiales).
  static bool isSafeFileName(String name) =>
      name.isNotEmpty &&
      name != '.' &&
      name != '..' &&
      !name.contains('/') &&
      !name.contains(r'\') &&
      !name.contains(':') &&
      !name.contains('\u0000');

  /// Error de la contraseña de una copia cifrada, o `null` si sirve.
  /// Nombre de los archivos de copia: `hoymoni-copia-20261201-1530.cifrado`.
  static const fileNamePrefix = 'hoymoni-copia';

  static String? validatePassword(String password, String confirmation) {
    if (password.length < minPasswordLength) {
      return 'Usa al menos $minPasswordLength caracteres.';
    }
    if (password != confirmation) return 'Las contraseñas no coinciden.';
    return null;
  }

  /// De las copias automáticas (de la más nueva a la más vieja), las que
  /// sobran y se deben borrar.
  static List<T> safetyCopiesToDelete<T>(List<T> newestFirst) =>
      newestFirst.length <= safetyCopiesKept
      ? const []
      : newestFirst.sublist(safetyCopiesKept);
}

/// Exportación de los movimientos a una hoja de Google Sheets en el Drive de
/// la persona (D87): cuándo toca, qué lleva el resumen y qué dice "Léeme".
/// Dart puro.
library;

import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import '../backup/drive_backup.dart';
import '../errors.dart';
import '../ledger/transaction.dart';

/// Por qué no se pudo exportar.
enum SheetsProblem {
  offline('No hay conexión a internet. Inténtalo otra vez cuando vuelva.'),
  notAllowed(
    'Hoymoni ya no tiene permiso para escribir en tu hoja de Google Sheets. '
    'Toca "Exportar ahora" para darlo otra vez.',
  ),
  sheetMissing(
    'No encontramos tu hoja "Hoymoni" en Google Drive: puede que la hayas '
    'borrado. Puedes crear una nueva.',
  ),
  storageFull(
    'Tu Google Drive no tiene espacio. Libera espacio para que la hoja se '
    'pueda actualizar.',
  ),
  cancelled('No se dio el permiso de Google.'),
  unavailable(
    'Google Sheets no está disponible en este momento. Inténtalo más tarde.',
  ),
  failed('No se pudo actualizar la hoja. Inténtalo otra vez.');

  const SheetsProblem(this.message);

  final String message;

  static SheetsProblem? byName(String? name) => values.asNameMap()[name];

  /// Puede arreglarse solo al rato.
  bool get isTemporary =>
      this == offline || this == unavailable || this == failed;

  /// No se arregla sin que la persona haga algo: se avisa la primera vez.
  bool get needsPerson =>
      this == notAllowed || this == sheetMissing || this == storageFull;
}

final class SheetsException extends DomainException {
  SheetsException(this.problem) : super(problem.message);

  final SheetsProblem problem;
}

/// Lo que se recuerda en este teléfono. No va en la base de datos ni viaja en
/// las copias: la hoja es de esta instalación.
final class SheetsExportState {
  const SheetsExportState({
    this.isEnabled = false,
    this.weekly = true,
    this.email,
    this.folderId,
    this.spreadsheetId,
    this.lastExportAt,
    this.lastRows,
    this.failures = 0,
    this.lastProblem,
  });

  /// Aceptó el aviso, dio el permiso y la hoja existe (o existía).
  final bool isEnabled;

  /// Actualizarla sola cada semana.
  final bool weekly;

  /// La cuenta de Google donde está la hoja.
  final String? email;

  /// La carpeta "Hoymoni" y la hoja que creó la app. Nunca se buscan otras.
  final String? folderId;
  final String? spreadsheetId;

  final DateTime? lastExportAt;

  /// Cuántos movimientos llevó la última exportación.
  final int? lastRows;

  /// Intentos fallidos seguidos desde la última exportación correcta.
  final int failures;
  final SheetsProblem? lastProblem;

  SheetsExportState copyWith({
    bool? weekly,
    String? folderId,
    String? spreadsheetId,
    DateTime? lastExportAt,
    int? lastRows,
    int? failures,
    SheetsProblem? Function()? lastProblem,
  }) => SheetsExportState(
    isEnabled: isEnabled,
    weekly: weekly ?? this.weekly,
    email: email,
    folderId: folderId ?? this.folderId,
    spreadsheetId: spreadsheetId ?? this.spreadsheetId,
    lastExportAt: lastExportAt ?? this.lastExportAt,
    lastRows: lastRows ?? this.lastRows,
    failures: failures ?? this.failures,
    lastProblem: lastProblem == null ? this.lastProblem : lastProblem(),
  );

  /// La hoja ya no está: hay que ofrecer una nueva.
  bool get isMissing => isEnabled && lastProblem == SheetsProblem.sheetMissing;

  /// Hay que avisar: falló varias veces seguidas, o necesita a la persona.
  bool get needsAttention =>
      isEnabled &&
      (failures >= SheetsExportRules.failuresToWarn ||
          (failures > 0 && (lastProblem?.needsPerson ?? false)));

  /// El enlace para abrirla.
  Uri? get url => switch (spreadsheetId) {
    null => null,
    final id => Uri.https('docs.google.com', '/spreadsheets/d/$id/edit'),
  };
}

/// Una fila del resumen: un mes o una categoría, en una moneda.
typedef SummaryRow = ({String label, String currency});

/// Un mes del resumen (`year`, `month`) en una moneda.
typedef SummaryMonth = ({int year, int month, String currency});

abstract final class SheetsExportRules {
  /// El único permiso que se pide: los archivos que crea la propia app. Con
  /// él no se puede ver ningún otro archivo del Drive.
  static const scope = 'https://www.googleapis.com/auth/drive.file';

  static const folderName = 'Hoymoni';
  static const fileName = 'Hoymoni';

  static const movementsTab = 'Movimientos';
  static const summaryTab = 'Resumen';
  static const readmeTab = 'Léeme';

  /// Las pestañas que la app escribe. Las demás son de la persona.
  static const ownTabs = [movementsTab, summaryTab, readmeTab];

  static const weekDays = 7;
  static const failuresToWarn = 3;

  /// Con la app cerrada, Android da unos 10 minutos.
  static const backgroundTime = Duration(minutes: 6);

  /// Ya pasó un día más de lo previsto: el teléfono no la hizo a tiempo.
  static bool isOverdue(SheetsExportState state, DateTime now) {
    if (!state.isEnabled || !state.weekly || state.isMissing) return false;
    final last = state.lastExportAt;
    return last != null &&
        now.difference(last) > const Duration(days: weekDays + 1);
  }

  /// Cuánto esperar para la primera exportación semanal: el mismo día que la
  /// próxima copia automática en Drive, si están activas; si no, una semana
  /// después de la última exportación (D87). Nunca menos de una hora, para no
  /// repetir la que se acaba de hacer.
  static Duration firstDelay({
    required DriveBackupState backups,
    required SheetsExportState sheets,
    required DateTime now,
    bool backupsJustScheduled = false,
  }) {
    DateTime next;
    if (backups.isEnabled) {
      final days = Duration(days: backups.frequency.days);
      final last = backups.lastSuccessAt;
      next = backupsJustScheduled || last == null ? now.add(days) : last;
      while (!next.isAfter(now)) {
        next = next.add(days);
      }
    } else {
      next = (sheets.lastExportAt ?? now).add(const Duration(days: weekDays));
    }
    final delay = next.difference(now);
    return delay < const Duration(hours: 1) ? const Duration(hours: 1) : delay;
  }

  // ------------------------------------------------------------- Resumen

  static const incomeTypes = {TransactionType.income};

  /// Lo que cuenta como gasto en el resumen. Un gasto compartido cuenta por
  /// lo que salió de la cuenta (la hoja no sabe cuál fue tu parte), y las
  /// devoluciones lo restan. Transferencias, pagos de tarjeta, préstamos,
  /// cuotas de préstamo y ajustes no son ingreso ni gasto.
  static const expenseTypes = {
    TransactionType.expense,
    TransactionType.cardFee,
    TransactionType.sharedExpense,
  };

  static const refundType = TransactionType.refund;

  /// Meses con algún ingreso o gasto, del más nuevo al más viejo, en cada
  /// moneda.
  static List<SummaryMonth> months(Iterable<TransactionView> txs) {
    final found = <SummaryMonth>{
      for (final t in txs)
        if (_counts(t.type))
          (year: t.date.year, month: t.date.month, currency: t.currencyCode),
    };
    return found.toList()..sort((a, b) {
      final byDate = (b.year * 12 + b.month).compareTo(a.year * 12 + a.month);
      return byDate != 0 ? byDate : a.currency.compareTo(b.currency);
    });
  }

  /// Categorías con algún ingreso o gasto, por nombre, en cada moneda. Los
  /// movimientos sin categoría van en "Sin categoría".
  static List<SummaryRow> categories(Iterable<TransactionView> txs) {
    final found = <SummaryRow>{
      for (final t in txs)
        if (_counts(t.type))
          (label: categoryLabel(t), currency: t.currencyCode),
    };
    return found.toList()..sort((a, b) {
      final byName = a.label.toLowerCase().compareTo(b.label.toLowerCase());
      return byName != 0 ? byName : a.currency.compareTo(b.currency);
    });
  }

  static const noCategory = 'Sin categoría';

  /// Lo que dice la columna "Categoría" de un movimiento, o [noCategory]
  /// (la hoja deja la celda vacía).
  static String categoryLabel(TransactionView t) => switch (t.categoryName) {
    null || '' => noCategory,
    final name => name,
  };

  static bool _counts(TransactionType type) =>
      incomeTypes.contains(type) ||
      expenseTypes.contains(type) ||
      type == refundType;

  /// Los totales que debería mostrar el resumen, calculados aquí con
  /// enteros: para comprobarlo en las pruebas y en el teléfono.
  /// [withGmf]: sumar el cuatro por mil al gasto (D106), como en el resumen
  /// por mes.
  static ({Money income, Money expense}) totals(
    Iterable<TransactionView> txs, {
    required String currency,
    bool Function(TransactionView)? where,
    bool withGmf = true,
  }) {
    var income = 0;
    var expense = 0;
    for (final t in txs) {
      if (t.currencyCode != currency || !(where?.call(t) ?? true)) continue;
      if (incomeTypes.contains(t.type)) income += t.amount.minor;
      if (expenseTypes.contains(t.type)) expense += t.amount.minor;
      if (t.type == refundType) expense -= t.amount.minor;
      if (withGmf && t.gmf != null) expense += t.gmf!.minor;
    }
    return (income: Money(income, currency), expense: Money(expense, currency));
  }

  // ------------------------------------------------------------- Formatos

  /// Días desde el 30-dic-1899: así guardan las fechas Sheets y Excel.
  static int serialDate(LocalDate date) => DateTime.utc(
    date.year,
    date.month,
    date.day,
  ).difference(DateTime.utc(1899, 12, 30)).inDays;

  /// Formato de un importe en [currency]: su símbolo y los decimales que se
  /// muestran en la app (`"US$"#,##0.00`).
  static String currencyPattern(Currency currency) {
    final symbol = currency.symbol.replaceAll('"', '');
    final decimals = currency.displayDecimals == 0
        ? ''
        : '.${'0' * currency.displayDecimals}';
    return '"$symbol"#,##0$decimals';
  }

  static const monthNames = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];

  static String monthLabel(int year, int month) =>
      '${monthNames[month - 1]} $year';

  /// El texto de la pestaña "Léeme", un párrafo por fila.
  static List<String> readme(DateTime exportedAt) => [
    'Hoja de Hoymoni',
    'La crea y la actualiza Hoymoni desde tu teléfono. Hoymoni no tiene '
        'servidores y no ve estos datos.',
    'Las pestañas "$movementsTab" y "$summaryTab" se borran y se vuelven a '
        'escribir en cada exportación. Lo que cambies en ellas se pierde.',
    'Para tus propios cálculos, gráficos o notas, crea una pestaña nueva: '
        'Hoymoni no la toca.',
    '"$movementsTab" tiene las mismas columnas que la exportación a Excel de '
        'la app. Si la descargas como Excel (.xlsx), la puedes volver a '
        'importar en Hoymoni.',
    '"$summaryTab" suma, por mes y por categoría y en cada moneda, los '
        'ingresos y los gastos. Los gastos son el total pagado, no tu parte: '
        'un gasto compartido cuenta por todo lo que pagaste, y las '
        'devoluciones restan. Las transferencias, los pagos de tarjeta, los '
        'préstamos, las cuotas de préstamo (con sus intereses) y los ajustes '
        'no se suman. Por eso los totales pueden no coincidir con Informes.',
    'Para dejar de actualizarla: Hoymoni › Ajustes › Google Sheets › '
        'Desconectar. La hoja se queda en tu Drive hasta que la borres.',
    'Última exportación: ${_stamp(exportedAt)}.',
  ];

  static String _stamp(DateTime at) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${at.day} de ${monthNames[at.month - 1].toLowerCase()} de '
        '${at.year}, ${two(at.hour)}:${two(at.minute)}';
  }
}

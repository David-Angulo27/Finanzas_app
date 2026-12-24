import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import '../accounts/account.dart';
import '../categories/category.dart';
import '../errors.dart';
import '../ledger/gmf.dart';
import '../ledger/ledger_rules.dart';
import '../ledger/transaction.dart';
import '../ledger/transaction_filter.dart';
import 'import_values.dart';

/// Datos que la app sabe leer de un archivo. Cada uno se asigna a una
/// columna del archivo (o a ninguna).
enum ImportField {
  date('Fecha', required: true),
  amount('Importe (con signo o positivo)'),
  outflow('Salida / débito / cargo'),
  inflow('Entrada / crédito / abono'),
  description('Descripción'),
  type('Tipo (gasto / ingreso / transferencia)'),
  category('Categoría'),
  account('Cuenta'),
  toAccount('Cuenta de destino (transferencias)'),

  /// El cuatro por mil (D106). Solo se lee en filas en pesos.
  gmf('4×1.000 (solo en pesos)');

  const ImportField(this.label, {this.required = false});

  final String label;
  final bool required;
}

/// Cómo saber si una fila es gasto o ingreso cuando el archivo no tiene una
/// columna "Tipo".
enum SignRule {
  negativeIsExpense('Negativo = gasto, positivo = ingreso'),
  allExpenses('Todos son gastos'),
  allIncome('Todos son ingresos');

  const SignRule(this.label);

  final String label;
}

/// Cómo leer el archivo: qué columna es cada dato y qué valores usar
/// cuando falta información (la cuenta, la categoría…).
final class ImportMapping {
  const ImportMapping({
    required this.columns,
    this.hasHeader = true,
    this.defaultAccountId,
    this.defaultExpenseCategoryId,
    this.defaultIncomeCategoryId,
    this.signRule = SignRule.negativeIsExpense,
    this.dateOrder = DateOrder.dayMonth,
  });

  /// Columna (desde 0) de cada dato.
  final Map<ImportField, int> columns;
  final bool hasHeader;

  /// Cuenta para filas sin columna "Cuenta" (o con la celda vacía).
  final String? defaultAccountId;

  /// Categorías para filas sin categoría o con una que no existe.
  final String? defaultExpenseCategoryId;
  final String? defaultIncomeCategoryId;
  final SignRule signRule;
  final DateOrder dateOrder;

  bool get hasAmount =>
      columns.containsKey(ImportField.amount) ||
      columns.containsKey(ImportField.outflow) ||
      columns.containsKey(ImportField.inflow);

  /// Lo que falta para poder importar; vacío si está completo.
  List<String> get missing => [
    if (!columns.containsKey(ImportField.date)) 'Elige la columna de la fecha.',
    if (!hasAmount) 'Elige la columna del importe.',
    if (!columns.containsKey(ImportField.account) && defaultAccountId == null)
      'Elige la cuenta de los movimientos.',
  ];

  ImportMapping copyWith({
    Map<ImportField, int>? columns,
    bool? hasHeader,
    String? Function()? defaultAccountId,
    String? Function()? defaultExpenseCategoryId,
    String? Function()? defaultIncomeCategoryId,
    SignRule? signRule,
    DateOrder? dateOrder,
  }) => ImportMapping(
    columns: columns ?? this.columns,
    hasHeader: hasHeader ?? this.hasHeader,
    defaultAccountId: defaultAccountId != null
        ? defaultAccountId()
        : this.defaultAccountId,
    defaultExpenseCategoryId: defaultExpenseCategoryId != null
        ? defaultExpenseCategoryId()
        : this.defaultExpenseCategoryId,
    defaultIncomeCategoryId: defaultIncomeCategoryId != null
        ? defaultIncomeCategoryId()
        : this.defaultIncomeCategoryId,
    signRule: signRule ?? this.signRule,
    dateOrder: dateOrder ?? this.dateOrder,
  );

  /// Propone columnas según los nombres del encabezado ("Fecha", "Concepto",
  /// "Valor", "Débito", "Crédito"…). Siempre se puede corregir a mano.
  static Map<ImportField, int> guessColumns(List<String> header) {
    final found = <ImportField, int>{};
    for (final (i, raw) in header.indexed) {
      final h = TransactionFilter.normalize(raw);
      final field = switch (h) {
        _ when _any(h, ['fecha', 'date', 'dia']) => ImportField.date,
        _ when _any(h, ['4×1', '4x1', '4 x 1', 'gmf', 'cuatro por mil']) =>
          ImportField.gmf,
        _ when _any(h, ['destino', 'hacia']) => ImportField.toAccount,
        _ when _any(h, ['debito', 'cargo', 'retiro', 'salida', 'egreso']) =>
          ImportField.outflow,
        _ when _any(h, ['credito', 'abono', 'deposito', 'entrada']) =>
          ImportField.inflow,
        _ when _any(h, ['importe', 'valor', 'monto', 'amount', 'total']) =>
          ImportField.amount,
        _
            when _any(h, [
              'descripcion',
              'concepto',
              'detalle',
              'description',
              'referencia',
              'nota',
            ]) =>
          ImportField.description,
        _ when _any(h, ['tipo', 'type']) => ImportField.type,
        _ when _any(h, ['categoria', 'category', 'rubro']) =>
          ImportField.category,
        _ when _any(h, ['cuenta', 'account', 'origen', 'medio']) =>
          ImportField.account,
        _ => null,
      };
      if (field != null) found.putIfAbsent(field, () => i);
    }
    return found;
  }

  static bool _any(String header, List<String> words) =>
      words.any(header.contains);
}

/// Estado de una fila del archivo tras validarla.
enum ImportRowStatus {
  /// Se importará.
  ready,

  /// Igual a un movimiento que ya existe: no se importa salvo que el usuario
  /// lo pida.
  duplicate,

  /// Tiene errores: nunca se importa.
  error,
}

final class ImportRow {
  const ImportRow({
    required this.line,
    required this.cells,
    this.draft,
    this.errors = const [],
    this.warnings = const [],
    this.duplicateOfExisting = false,
  });

  /// Número de fila en el archivo (desde 1, como en Excel).
  final int line;
  final List<String> cells;
  final TransactionDraft? draft;
  final List<String> errors;

  /// Avisos que no impiden importar (p. ej. categoría desconocida →
  /// "Otros gastos").
  final List<String> warnings;
  final bool duplicateOfExisting;

  ImportRowStatus get status => errors.isNotEmpty || draft == null
      ? ImportRowStatus.error
      : duplicateOfExisting
      ? ImportRowStatus.duplicate
      : ImportRowStatus.ready;
}

/// Resultado de leer y validar todo el archivo. No escribe nada: es la
/// vista previa que el usuario confirma.
final class ImportPlan {
  const ImportPlan(this.rows);

  /// Largo máximo de una descripción (el mismo de la base de datos).
  static const maxDescription = 200;

  final List<ImportRow> rows;

  Iterable<ImportRow> get ready =>
      rows.where((r) => r.status == ImportRowStatus.ready);
  Iterable<ImportRow> get duplicates =>
      rows.where((r) => r.status == ImportRowStatus.duplicate);
  Iterable<ImportRow> get errors =>
      rows.where((r) => r.status == ImportRowStatus.error);

  /// Borradores a importar: las filas listas y, si se piden, también los
  /// posibles duplicados. Las filas con error nunca.
  List<TransactionDraft> drafts({bool includeDuplicates = false}) => [
    for (final r in rows)
      if (r.status == ImportRowStatus.ready ||
          (includeDuplicates && r.status == ImportRowStatus.duplicate))
        r.draft!,
  ];

  /// Gastos e ingresos que se importarían, por moneda.
  List<TransactionSummary> summary({bool includeDuplicates = false}) =>
      TransactionSummary.of([
        for (final (i, d) in drafts(
          includeDuplicates: includeDuplicates,
        ).indexed)
          _previewView('$i', d),
      ]);

  static TransactionView _previewView(String id, TransactionDraft d) =>
      TransactionView(
        id: id,
        type: d.type,
        date: d.date,
        gmf: d.gmf,
        lines: [
          TransactionLine(accountId: '', accountName: '', amount: _moved(d)),
        ],
      );

  /// Lo que mueve la cuenta principal, con signo y con el cuatro por mil.
  static Money _moved(TransactionDraft d) {
    final gmf = d.gmf ?? Money.zero(d.amount.currencyCode);
    return d is IncomeDraft ? d.amount - gmf : -(d.amount + gmf);
  }

  /// Lee [table] (filas del archivo) con [mapping], valida cada fila con las
  /// mismas reglas que un registro manual y marca posibles duplicados de
  /// [existing].
  static ImportPlan build(
    List<List<String>> table, {
    required ImportMapping mapping,
    required Map<String, Account> accounts,
    required Map<String, Category> categories,
    required List<TransactionView> existing,
  }) {
    final byName = _AccountLookup(accounts.values);
    final cats = _CategoryLookup(categories.values);
    final existingKeys = {for (final t in existing) ..._keysOfView(t)};
    final rows = <ImportRow>[];

    for (final (index, cells) in table.indexed) {
      if (index == 0 && mapping.hasHeader) continue;
      rows.add(
        _row(
          line: index + 1,
          cells: cells,
          mapping: mapping,
          accounts: accounts,
          categories: categories,
          byName: byName,
          cats: cats,
          existingKeys: existingKeys,
        ),
      );
    }
    return ImportPlan(rows);
  }

  static ImportRow _row({
    required int line,
    required List<String> cells,
    required ImportMapping mapping,
    required Map<String, Account> accounts,
    required Map<String, Category> categories,
    required _AccountLookup byName,
    required _CategoryLookup cats,
    required Set<String> existingKeys,
  }) {
    String cell(ImportField f) {
      final i = mapping.columns[f];
      return i == null || i >= cells.length ? '' : cells[i].trim();
    }

    final errors = <String>[];
    final warnings = <String>[];

    final date = ImportValues.date(
      cell(ImportField.date),
      order: mapping.dateOrder,
    );
    if (date == null) {
      errors.add('Fecha no válida: "${cell(ImportField.date)}".');
    }

    // Cuenta: la de la columna, o la elegida para todo el archivo.
    final accountText = cell(ImportField.account);
    final Account? account = accountText.isEmpty
        ? accounts[mapping.defaultAccountId]
        : byName.find(accountText);
    if (account == null) {
      errors.add(
        accountText.isEmpty
            ? 'Falta la cuenta.'
            : 'No hay una cuenta llamada "$accountText".',
      );
    }
    final currency = Currencies.byCode(
      account?.currencyCode ?? Currencies.cop.code,
    );

    // Importe y tipo.
    final signed = _signedAmount(cell, mapping, currency, errors);
    final typeText = TransactionFilter.normalize(cell(ImportField.type));
    TransactionType? type;
    if (typeText.isNotEmpty) {
      type = switch (typeText) {
        _ when typeText.startsWith('gasto') || typeText == 'expense' =>
          TransactionType.expense,
        _ when typeText.startsWith('ingreso') || typeText == 'income' =>
          TransactionType.income,
        _ when typeText.startsWith('transfer') => TransactionType.transfer,
        _ => null,
      };
      if (type == null) {
        errors.add(
          'Tipo "${cell(ImportField.type)}" no se puede importar (solo '
          'gastos, ingresos y transferencias).',
        );
      }
    } else if (signed != null) {
      type = switch (mapping.signRule) {
        SignRule.allExpenses => TransactionType.expense,
        SignRule.allIncome => TransactionType.income,
        SignRule.negativeIsExpense =>
          signed.isNegative ? TransactionType.expense : TransactionType.income,
      };
    }
    final amount = signed?.abs();
    if (amount != null && amount.isZero) errors.add('El importe es cero.');

    // El cuatro por mil (D106): solo en pesos; en otra moneda no se aplica.
    Money? gmf;
    final gmfText = cell(ImportField.gmf);
    if (gmfText.isNotEmpty) {
      final value = ImportValues.amount(gmfText, currency);
      if (value == null) {
        errors.add('${Gmf.label} no válido: "$gmfText".');
      } else if (!value.isZero) {
        if (Gmf.appliesTo(currency.code)) {
          gmf = value.abs();
        } else {
          warnings.add(
            'El ${Gmf.label} solo se aplica en pesos (COP): esta fila se '
            'importa sin él.',
          );
        }
      }
    }

    var description = cell(ImportField.description);
    if (description.length > maxDescription) {
      description = description.substring(0, maxDescription);
      warnings.add('Descripción recortada a $maxDescription caracteres.');
    }
    if (errors.isNotEmpty || date == null || account == null || type == null) {
      return ImportRow(line: line, cells: cells, errors: errors);
    }

    // Categoría: por nombre; si no existe o falta, la predeterminada.
    String? categoryFor(CategoryKind kind) {
      final text = cell(ImportField.category);
      final found = text.isEmpty ? null : cats.find(text, kind);
      if (found != null) return found.id;
      final fallback = kind == CategoryKind.expense
          ? mapping.defaultExpenseCategoryId
          : mapping.defaultIncomeCategoryId;
      if (text.isNotEmpty && fallback != null) {
        warnings.add(
          'Categoría "$text" no existe: se usa '
          '"${categories[fallback]?.name ?? '?'}".',
        );
      }
      return fallback;
    }

    final TransactionDraft draft;
    switch (type) {
      case TransactionType.expense:
        final c = categoryFor(CategoryKind.expense);
        if (c == null) {
          return ImportRow(
            line: line,
            cells: cells,
            errors: const ['Falta la categoría de gasto.'],
          );
        }
        draft = ExpenseDraft(
          date: date,
          amount: amount!,
          gmf: gmf,
          accountId: account.id,
          categoryId: c,
          description: description,
        );
      case TransactionType.income:
        final c = categoryFor(CategoryKind.income);
        if (c == null) {
          return ImportRow(
            line: line,
            cells: cells,
            errors: const ['Falta la categoría de ingreso.'],
          );
        }
        draft = IncomeDraft(
          date: date,
          amount: amount!,
          gmf: gmf,
          accountId: account.id,
          categoryId: c,
          description: description,
        );
      case TransactionType.transfer:
        final toText = cell(ImportField.toAccount);
        final to = toText.isEmpty ? null : byName.find(toText);
        if (to == null) {
          return ImportRow(
            line: line,
            cells: cells,
            errors: [
              toText.isEmpty
                  ? 'Falta la cuenta de destino de la transferencia.'
                  : 'No hay una cuenta llamada "$toText".',
            ],
          );
        }
        draft = TransferDraft(
          date: date,
          amount: amount!,
          gmf: gmf,
          fromAccountId: account.id,
          toAccountId: to.id,
          description: description,
        );
      default:
        return ImportRow(line: line, cells: cells, errors: errors);
    }

    // Las mismas reglas que un registro manual (cuenta archivada, moneda…).
    try {
      LedgerRules.buildEntries(
        draft,
        accounts: accounts,
        categories: categories,
      );
    } on DomainException catch (e) {
      return ImportRow(line: line, cells: cells, errors: [e.message]);
    }

    return ImportRow(
      line: line,
      cells: cells,
      draft: draft,
      warnings: warnings,
      duplicateOfExisting: existingKeys.contains(_keyOfDraft(draft)),
    );
  }

  static Money? _signedAmount(
    String Function(ImportField) cell,
    ImportMapping mapping,
    Currency currency,
    List<String> errors,
  ) {
    Money? read(ImportField f) {
      final text = cell(f);
      if (text.isEmpty) return null;
      final m = ImportValues.amount(text, currency);
      if (m == null) errors.add('Importe no válido: "$text".');
      return m;
    }

    final single = read(ImportField.amount);
    if (single != null) return single;
    final out = read(ImportField.outflow);
    final inflow = read(ImportField.inflow);
    if (out != null && !out.isZero) return -out.abs();
    if (inflow != null && !inflow.isZero) return inflow.abs();
    if (errors.isEmpty) errors.add('Falta el importe.');
    return null;
  }

  /// Clave de duplicado: misma fecha, misma cuenta, mismo importe con signo
  /// y misma descripción (sin tildes ni mayúsculas).
  static String _key(
    LocalDate date,
    String accountId,
    Money signed,
    String? description,
  ) =>
      '${date.toIso()}|$accountId|${signed.minor}|${signed.currencyCode}|'
      '${TransactionFilter.normalize(description ?? '')}';

  static String _keyOfDraft(TransactionDraft d) => switch (d) {
    IncomeDraft(:final accountId) || ExpenseDraft(:final accountId) => _key(
      d.date,
      accountId,
      _moved(d),
      d.description,
    ),
    TransferDraft(:final fromAccountId) => _key(
      d.date,
      fromAccountId,
      _moved(d),
      d.description,
    ),
    _ => '',
  };

  static Iterable<String> _keysOfView(TransactionView t) => [
    for (final l in t.lines) _key(t.date, l.accountId, l.amount, t.description),
  ];
}

class _AccountLookup {
  _AccountLookup(Iterable<Account> accounts)
    : _byName = {
        for (final a in accounts) TransactionFilter.normalize(a.name): a,
      };

  final Map<String, Account> _byName;

  Account? find(String name) => _byName[TransactionFilter.normalize(name)];
}

class _CategoryLookup {
  _CategoryLookup(Iterable<Category> categories)
    : _all = categories.where((c) => !c.isArchived).toList();

  final List<Category> _all;

  /// Por nombre, sin tildes ni mayúsculas, y sin el emoji si lo trae.
  Category? find(String text, CategoryKind kind) {
    final wanted = TransactionFilter.normalize(
      text.replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), ''),
    );
    return _all
        .where(
          (c) =>
              c.kind == kind && TransactionFilter.normalize(c.name) == wanted,
        )
        .firstOrNull;
  }
}

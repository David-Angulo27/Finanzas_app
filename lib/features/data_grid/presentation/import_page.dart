import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/money/money_formatter.dart';
import '../../../data/io/xlsx.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/import/import_values.dart';
import '../../../domain/import/transaction_import.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';

/// Resultado de una importación confirmada.
typedef ImportResult = ({String batchId, int count});

enum _Show { all, errors, duplicates }

/// Importar un archivo: elegir qué columna es cada dato, revisar la vista
/// previa (errores y posibles duplicados) y confirmar. Nada se guarda hasta
/// confirmar, y entonces todo entra junto (o nada). Las filas con errores
/// nunca se importan.
class ImportPage extends ConsumerStatefulWidget {
  const ImportPage({required this.fileName, required this.table, super.key});

  final String fileName;

  /// Filas del archivo, ya leídas como texto.
  final List<List<String>> table;

  @override
  ConsumerState<ImportPage> createState() => _ImportPageState();
}

class _ImportPageState extends ConsumerState<ImportPage> {
  ImportMapping? _mapping;
  var _includeDuplicates = false;
  var _show = _Show.all;
  var _saving = false;

  /// Vista previa máxima (el resumen siempre cuenta todas las filas).
  static const _previewLimit = 300;

  int get _width =>
      widget.table.map((r) => r.length).fold(0, (a, b) => a > b ? a : b);

  ImportMapping _initialMapping(
    List<Account> accounts,
    List<Category> categories,
  ) {
    String? category(String name, CategoryKind kind) => categories
        .where((c) => c.kind == kind && c.name == name && !c.isArchived)
        .firstOrNull
        ?.id;
    final active = accounts.where((a) => !a.isArchived).toList();
    return ImportMapping(
      columns: ImportMapping.guessColumns(widget.table.first),
      // Con una sola cuenta no hay nada que elegir.
      defaultAccountId: active.length == 1 ? active.single.id : null,
      defaultExpenseCategoryId: category('Otros gastos', CategoryKind.expense),
      defaultIncomeCategoryId: category('Otros ingresos', CategoryKind.income),
    );
  }

  /// "B · Valor" o "Columna B".
  String _columnLabel(int i) {
    final letter = Xlsx.columnName(i);
    final header = _mapping!.hasHeader && i < widget.table.first.length
        ? widget.table.first[i].trim()
        : '';
    return header.isEmpty ? 'Columna $letter' : '$letter · $header';
  }

  @override
  Widget build(BuildContext context) {
    final accounts = [
      for (final b
          in ref.watch(accountBalancesProvider).value ??
              const <AccountBalance>[])
        // Las deudas con personas tienen su propia pantalla.
        if (!b.account.kind.isInternal) b.account,
    ];
    final categories =
        ref.watch(categoriesProvider).value ?? const <Category>[];
    final existing =
        ref.watch(transactionsProvider).value ?? const <TransactionView>[];
    if (_mapping == null && (accounts.isEmpty || categories.isEmpty)) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final mapping = _mapping ??= _initialMapping(accounts, categories);
    final missing = mapping.missing;
    final plan = missing.isEmpty
        ? ImportPlan.build(
            widget.table,
            mapping: mapping,
            accounts: {for (final a in accounts) a.id: a},
            categories: {for (final c in categories) c.id: c},
            existing: existing,
          )
        : null;
    final toImport = plan?.drafts(includeDuplicates: _includeDuplicates) ?? [];

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Importar movimientos')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.only(bottom: 24)),
        children: [
          ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(widget.fileName),
            subtitle: Text('${widget.table.length} filas · $_width columnas'),
          ),
          SwitchListTile(
            key: const Key('import-has-header'),
            title: const Text('La primera fila tiene los títulos'),
            value: mapping.hasHeader,
            onChanged: (v) =>
                setState(() => _mapping = mapping.copyWith(hasHeader: v)),
          ),
          _section(context, '1. ¿A qué cuenta van?'),
          _accountPicker(accounts, mapping),
          _section(context, '2. ¿Qué columna es cada dato?'),
          for (final field in ImportField.values) _fieldPicker(field, mapping),
          _section(context, '3. Opciones'),
          if (!mapping.columns.containsKey(ImportField.type) &&
              mapping.columns.containsKey(ImportField.amount))
            _signPicker(mapping),
          _dateOrderPicker(mapping),
          _categoryPicker(categories, mapping, CategoryKind.expense),
          _categoryPicker(categories, mapping, CategoryKind.income),
          _section(context, '4. Revisión'),
          if (plan == null)
            for (final m in missing)
              ListTile(
                leading: Icon(
                  Icons.info_outline,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(m),
              )
          else ...[
            _Summary(
              plan: plan,
              includeDuplicates: _includeDuplicates,
              onIncludeDuplicates: (v) =>
                  setState(() => _includeDuplicates = v),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: SegmentedButton<_Show>(
                segments: [
                  const ButtonSegment(value: _Show.all, label: Text('Todas')),
                  ButtonSegment(
                    value: _Show.errors,
                    label: Text('Errores (${plan.errors.length})'),
                  ),
                  ButtonSegment(
                    value: _Show.duplicates,
                    label: Text('Duplicados (${plan.duplicates.length})'),
                  ),
                ],
                selected: {_show},
                onSelectionChanged: (s) => setState(() => _show = s.single),
              ),
            ),
            ..._preview(plan),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  plan == null
                      ? missing.first
                      : '${plan.ready.length} listas · '
                            '${plan.duplicates.length} posibles duplicados · '
                            '${plan.errors.length} con errores',
                  key: const Key('import-status'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: plan == null
                        ? Theme.of(context).colorScheme.error
                        : null,
                  ),
                ),
              ),
              FilledButton.icon(
                key: const Key('import-confirm'),
                onPressed: toImport.isEmpty || _saving
                    ? null
                    : () => unawaited(_confirm(plan!, toImport)),
                icon: const Icon(Icons.check),
                label: Text(
                  toImport.isEmpty
                      ? 'Nada para importar'
                      : 'Importar ${_count(toImport.length)}',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleMedium
          ?.copyWith(color: Theme.of(context).colorScheme.primary),
    ),
  );

  Widget _dropdown<T>({
    required Key key,
    required String label,
    required T? value,
    required List<(T?, String)> options,
    required ValueChanged<T?> onChanged,
  }) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
    child: DropdownButtonFormField<T?>(
      borderRadius: BorderRadius.circular(AppRadii.field),
      key: key,
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: label, isDense: true),
      items: [
        for (final (v, text) in options)
          DropdownMenuItem(
            value: v,
            child: EmojiText(text, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    ),
  );

  Widget _fieldPicker(ImportField field, ImportMapping mapping) => _dropdown(
    key: Key('import-field-${field.name}'),
    label: field.required ? '${field.label} *' : field.label,
    value: mapping.columns[field],
    options: [
      (null, '— No está en el archivo —'),
      for (var i = 0; i < _width; i++) (i, _columnLabel(i)),
    ],
    onChanged: (i) => setState(() {
      final columns = {...mapping.columns}..remove(field);
      if (i != null) {
        // Una columna es un solo dato: se quita de donde estuviera.
        columns.removeWhere((_, c) => c == i);
        columns[field] = i;
      }
      _mapping = mapping.copyWith(columns: columns);
    }),
  );

  Widget _accountPicker(List<Account> accounts, ImportMapping mapping) =>
      _dropdown(
        key: const Key('import-account'),
        label: mapping.columns.containsKey(ImportField.account)
            ? 'Cuenta para filas sin cuenta'
            : 'Cuenta de los movimientos *',
        value: mapping.defaultAccountId,
        options: [
          (null, '— Elegir —'),
          for (final a in accounts)
            if (!a.isArchived) (a.id, '${a.name} · ${a.kind.label}'),
        ],
        onChanged: (id) => setState(
          () => _mapping = mapping.copyWith(defaultAccountId: () => id),
        ),
      );

  Widget _signPicker(ImportMapping mapping) => _dropdown(
    key: const Key('import-sign'),
    label: '¿Cómo saber si es gasto o ingreso?',
    value: mapping.signRule,
    options: [for (final r in SignRule.values) (r, r.label)],
    onChanged: (r) => setState(
      () => _mapping = mapping.copyWith(signRule: r ?? mapping.signRule),
    ),
  );

  Widget _dateOrderPicker(ImportMapping mapping) => _dropdown(
    key: const Key('import-date-order'),
    label: 'Formato de las fechas',
    value: mapping.dateOrder,
    options: [for (final o in DateOrder.values) (o, o.label)],
    onChanged: (o) => setState(
      () => _mapping = mapping.copyWith(dateOrder: o ?? mapping.dateOrder),
    ),
  );

  Widget _categoryPicker(
    List<Category> categories,
    ImportMapping mapping,
    CategoryKind kind,
  ) {
    final isExpense = kind == CategoryKind.expense;
    return _dropdown(
      key: Key('import-category-${kind.name}'),
      label: isExpense
          ? 'Categoría para gastos sin categoría'
          : 'Categoría para ingresos sin categoría',
      value: isExpense
          ? mapping.defaultExpenseCategoryId
          : mapping.defaultIncomeCategoryId,
      options: [
        (null, '— Ninguna (la fila queda con error) —'),
        for (final c in categories)
          if (c.kind == kind && !c.isArchived) (c.id, '${c.emoji} ${c.name}'),
      ],
      onChanged: (id) => setState(
        () => _mapping = isExpense
            ? mapping.copyWith(defaultExpenseCategoryId: () => id)
            : mapping.copyWith(defaultIncomeCategoryId: () => id),
      ),
    );
  }

  List<Widget> _preview(ImportPlan plan) {
    final rows = switch (_show) {
      _Show.all => plan.rows,
      _Show.errors => plan.errors.toList(),
      _Show.duplicates => plan.duplicates.toList(),
    };
    return [
      for (final r in rows.take(_previewLimit)) _PreviewRow(row: r),
      if (rows.length > _previewLimit)
        ListTile(
          title: Text(
            'Y ${rows.length - _previewLimit} filas más (cuentan en el '
            'resumen).',
          ),
        ),
    ];
  }

  Future<void> _confirm(ImportPlan plan, List<TransactionDraft> drafts) async {
    final skipped =
        plan.errors.length + (_includeDuplicates ? 0 : plan.duplicates.length);
    final ok = await confirmAction(
      context,
      title: 'Importar ${_count(drafts.length)}',
      message:
          'Los saldos se recalcularán con estos movimientos.'
          '${skipped == 0 ? '' : '\n\nNo se importarán $skipped filas (con errores o posibles duplicados).'}'
          '\n\nPodrás deshacer la importación completa desde la tabla '
          '(Importar y exportar → Importaciones anteriores).',
      confirmLabel: 'Importar',
    );
    if (!ok || !mounted) return;
    setState(() => _saving = true);
    try {
      final id = await ref
          .read(importRepositoryProvider)
          .importDrafts(widget.fileName, drafts);
      if (mounted) {
        Navigator.of(context)
            .pop<ImportResult>((batchId: id, count: drafts.length));
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showErrorSnack(context, e);
      }
    }
  }
}

String _count(int n) => n == 1 ? '1 movimiento' : '$n movimientos';

class _Summary extends StatelessWidget {
  const _Summary({
    required this.plan,
    required this.includeDuplicates,
    required this.onIncludeDuplicates,
  });

  final ImportPlan plan;
  final bool includeDuplicates;
  final ValueChanged<bool> onIncludeDuplicates;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final summaries = plan.summary(includeDuplicates: includeDuplicates);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final s in summaries)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(
              [
                if (!s.expense.isZero)
                  'Gastos ${MoneyFormatter.format(s.expense)}',
                if (!s.income.isZero)
                  'Ingresos ${MoneyFormatter.format(s.income)}',
              ].join(' · '),
              style: text.bodyMedium,
            ),
          ),
        if (plan.duplicates.isNotEmpty)
          SwitchListTile(
            key: const Key('import-include-duplicates'),
            title: const Text('Importar también los posibles duplicados'),
            subtitle: const Text(
              'Misma fecha, cuenta, importe y descripción que un movimiento '
              'que ya tienes.',
            ),
            value: includeDuplicates,
            onChanged: onIncludeDuplicates,
          ),
        const SizedBox(height: 8),
      ],
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.row});

  final ImportRow row;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final finance = Theme.of(context).extension<FinanceColors>()!;
    final draft = row.draft;
    final (icon, color, status) = switch (row.status) {
      ImportRowStatus.ready => (
        Icons.check_circle_outline,
        finance.income,
        'Lista',
      ),
      ImportRowStatus.duplicate => (
        Icons.content_copy_outlined,
        finance.warning,
        'Posible duplicado',
      ),
      ImportRowStatus.error => (Icons.error_outline, scheme.error, 'Error'),
    };
    final title = draft == null
        ? row.cells.where((c) => c.trim().isNotEmpty).join(' · ')
        : '${draft.type.label} · ${MoneyFormatter.format(draft.amount)} · '
              '${DateLabels.numeric(draft.date)}';
    final details = [
      if (draft?.description case final d? when d.isNotEmpty) d,
      ...row.errors,
      ...row.warnings,
    ];
    return ListTile(
      key: Key('import-row-${row.line}'),
      dense: true,
      leading: Icon(icon, color: color, semanticLabel: status),
      title: Text(
        'Fila ${row.line}: $title',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: details.isEmpty ? null : Text(details.join('\n')),
    );
  }
}

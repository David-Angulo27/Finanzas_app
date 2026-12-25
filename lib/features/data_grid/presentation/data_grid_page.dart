import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../data/io/table_file.dart';
import '../../../data/io/transaction_export.dart';
import '../../../domain/achievements/achievement.dart';
import '../../../domain/errors.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/ledger/transaction_filter.dart';
import '../../../domain/ledger/transaction_table.dart';
import '../../../shared/emojis/transaction_drawing.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../achievements/achievement_providers.dart';
import '../../transactions/presentation/transaction_actions.dart';
import '../../transactions/presentation/transaction_editor.dart';
import '../../transactions/presentation/transaction_filter_bar.dart';
import 'cell_editor.dart';
import 'import_page.dart';

/// Modo datos: los mismos movimientos como hoja de cálculo. Tocar una celda
/// la edita; tocar un encabezado ordena; mantener presionada una fila abre
/// sus acciones. Importa y exporta Excel/CSV.
class DataGridPage extends ConsumerStatefulWidget {
  const DataGridPage({super.key});

  @override
  ConsumerState<DataGridPage> createState() => _DataGridPageState();
}

enum _Menu { exportXlsx, exportCsv, import, history }

class _DataGridPageState extends ConsumerState<DataGridPage> {
  final _search = TextEditingController();
  var _filter = const TransactionFilter();
  var _sort = TableSort.byDateDesc;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setFilter(TransactionFilter f) => setState(() => _filter = f);

  void _clearAll() {
    _search.clear();
    _setFilter(const TransactionFilter());
  }

  @override
  Widget build(BuildContext context) {
    final txs = ref.watch(transactionsProvider);
    final all = txs.value ?? const <TransactionView>[];
    final results = _sort.apply(_filter.apply(all));

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: const Text('Datos'),
        large: true,
        // La tabla se desplaza dentro de otra zona, la que va de lado a lado.
        scrollDepth: 1,
        header: txs is AsyncData && all.isNotEmpty
            ? _searchAndFilters(all, results)
            : null,
        actions: [
          PopupMenuButton<_Menu>(
            useRootNavigator: true,
            key: const Key('grid-menu'),
            tooltip: 'Importar y exportar',
            icon: const Icon(Icons.import_export),
            onSelected: (m) => unawaited(_onMenu(m, results)),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: _Menu.exportXlsx,
                enabled: results.isNotEmpty,
                child: const ListTile(
                  leading: Icon(Icons.table_view_outlined),
                  title: Text('Exportar a Excel'),
                ),
              ),
              PopupMenuItem(
                value: _Menu.exportCsv,
                enabled: results.isNotEmpty,
                child: const ListTile(
                  leading: Icon(Icons.description_outlined),
                  title: Text('Exportar a CSV'),
                ),
              ),
              const PopupMenuDivider(),
              const PopupMenuItem(
                value: _Menu.import,
                child: ListTile(
                  leading: Icon(Icons.upload_file_outlined),
                  title: Text('Importar archivo…'),
                ),
              ),
              const PopupMenuItem(
                value: _Menu.history,
                child: ListTile(
                  leading: Icon(Icons.history),
                  title: Text('Importaciones anteriores'),
                ),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('grid-new-row'),
        onPressed: () => unawaited(showTransactionEditor(context)),
        icon: const Icon(Icons.add),
        label: const Text('Nueva fila'),
      ),
      body: switch (txs) {
        AsyncError(:final error) => SafeArea(
          bottom: false,
          child: EmptyState(
            key: const Key('grid-error'),
            icon: Icons.error_outline,
            title: 'No se pudieron mostrar tus movimientos',
            message: errorMessage(error),
          ),
        ),
        AsyncData() => _body(all, results),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _body(List<TransactionView> all, List<TransactionView> results) {
    if (all.isEmpty) {
      return SafeArea(
        bottom: false,
        child: EmptyState(
          icon: Icons.table_chart_outlined,
          title: 'Tabla vacía',
          message:
              'Agrega una fila con "Nueva fila" o importa tus movimientos '
              'desde un archivo de Excel o CSV.',
          action: TextButton.icon(
            onPressed: () => unawaited(_import()),
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('Importar archivo'),
          ),
        ),
      );
    }
    return _Table(
      rows: results,
      sort: _sort,
      onSort: (c) => setState(() => _sort = _sort.toggle(c)),
      onCell: (tx, c) => unawaited(editCell(context, ref, tx, c)),
      onRowMenu: (tx) => unawaited(showQuickEdit(context, ref, tx)),
    );
  }

  /// Buscador y filtros: fijos bajo el título, sobre el mismo vidrio.
  Widget _searchAndFilters(
    List<TransactionView> all,
    List<TransactionView> results,
  ) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: TextField(
            key: const Key('grid-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Buscar en la tabla',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Borrar búsqueda',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _setFilter(_filter.copyWith(query: ''));
                      },
                    ),
              isDense: true,
              border: SoftInputBorder.pill,
              enabledBorder: SoftInputBorder.pill,
              focusedBorder: SoftInputBorder.pill.copyWith(
                borderSide: BorderSide(
                  color: Theme.of(context).colorScheme.primary,
                  width: 1.5,
                ),
              ),
            ),
            onChanged: (q) => _setFilter(_filter.copyWith(query: q)),
          ),
        ),
        TransactionFilterBar(
          filter: _filter,
          today: ref.today,
          currencies: {for (final t in all) t.currencyCode},
          onChanged: _setFilter,
        ),
        if (!_filter.isEmpty)
          FilterResultSummary(
            count: results.length,
            summaries: TransactionSummary.of(results),
            onClear: _clearAll,
          ),
        const SizedBox(height: 4),
      ],
    );
  }

  Future<void> _onMenu(_Menu menu, List<TransactionView> results) async {
    switch (menu) {
      case _Menu.exportXlsx:
        await _export(results, ExportFormat.xlsx);
      case _Menu.exportCsv:
        await _export(results, ExportFormat.csv);
      case _Menu.import:
        await _import();
      case _Menu.history:
        await _showImportHistory();
    }
  }

  /// Exporta lo que se ve: todos los movimientos o, con filtros, solo los
  /// del período, cuenta, tarjeta, categoría o búsqueda elegidos.
  Future<void> _export(List<TransactionView> rows, ExportFormat format) async {
    final ok = await confirmAction(
      context,
      title: 'Exportar ${_count(rows.length)}',
      message:
          '${_filter.isEmpty ? 'Todos tus movimientos' : 'Los movimientos que coinciden con la búsqueda y los filtros'}'
          ', en el orden de la tabla, como ${format.label}.\n\n'
          'Es una tabla para abrir en Excel o en otra app. Para guardar '
          'TODO (cuentas, tarjetas, cuotas, presupuestos…) usa la copia de '
          'seguridad en Ajustes.',
      confirmLabel: 'Exportar',
    );
    if (!ok || !mounted) return;
    try {
      await ref
          .read(fileSharerProvider)
          .share(
            TransactionExport.fileName(ref.today, format),
            TransactionExport.encode(rows, format),
            mimeType: format.mimeType,
          );
      ref.read(unlockAchievementProvider)(Achievement.sheetReady);
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _import() async {
    final PickedFile? file;
    final List<List<String>> table;
    try {
      file = await ref.read(filePickerProvider).pickSpreadsheet();
      if (file == null) return;
      table = TableFile.read(file);
    } on FormatException catch (e) {
      if (mounted) showErrorSnack(context, DomainException(e.message));
      return;
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
      return;
    }
    if (!mounted) return;
    final result = await Navigator.of(context).push<ImportResult>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ImportPage(fileName: file!.name, table: table),
      ),
    );
    if (result == null || !mounted) return;
    final repo = ref.read(importRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          duration: const Duration(seconds: 8),
          content: Text('Se importaron ${_count(result.count)}.'),
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: () => unawaited(() async {
              try {
                await repo.undo(result.batchId);
              } on Object catch (e) {
                messenger.showSnackBar(
                  SnackBar(content: Text(errorMessage(e))),
                );
              }
            }()),
          ),
        ),
      );
  }

  Future<void> _showImportHistory() => showSoftSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (_) => const _ImportHistory(),
  );
}

String _count(int n) => n == 1 ? '1 movimiento' : '$n movimientos';

/// Ancho de cada columna (la tabla se desplaza horizontalmente).
double _width(TableColumn c) => switch (c) {
  TableColumn.date => 100,
  TableColumn.type => 120,
  TableColumn.category => 160,
  TableColumn.description => 200,
  TableColumn.account => 170,
  TableColumn.card => 170,
  TableColumn.amount => 130,
};

/// Tabla propia: encabezado fijo, desplazamiento horizontal y filas
/// perezosas (solo se construyen las visibles). (D33)
class _Table extends StatelessWidget {
  const _Table({
    required this.rows,
    required this.sort,
    required this.onSort,
    required this.onCell,
    required this.onRowMenu,
  });

  final List<TransactionView> rows;
  final TableSort sort;
  final ValueChanged<TableColumn> onSort;
  final void Function(TransactionView, TableColumn) onCell;
  final ValueChanged<TransactionView> onRowMenu;

  static const _rowHeight = 48.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final width = TableColumn.values.map(_width).reduce((a, b) => a + b);
    final border = BorderSide(color: scheme.outlineVariant, width: 0.5);

    // Lo que tapan el título, el buscador y los filtros.
    final media = MediaQuery.of(context);
    final top = media.padding.top;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: width,
        child: Stack(
          children: [
            // Las filas pasan por detrás de la barra y de los títulos.
            Positioned.fill(
              child: MediaQuery(
                data: media.copyWith(
                  padding: media.padding.copyWith(top: top + _rowHeight),
                ),
                child: rows.isEmpty
                    ? const SafeArea(
                        bottom: false,
                        child: EmptyState(
                          icon: Icons.search_off,
                          title: 'Sin resultados',
                          message:
                              'Prueba con otra palabra o quita algún filtro.',
                        ),
                      )
                    : PageListView.builder(
                        key: const Key('grid-rows'),
                        padding: pageInsets(
                          context,
                          const EdgeInsets.only(bottom: 88),
                        ),
                        itemExtent: _rowHeight,
                        itemCount: rows.length,
                        itemBuilder: (context, i) => _Row(
                          tx: rows[i],
                          shaded: i.isOdd,
                          border: border,
                          onCell: onCell,
                          onMenu: onRowMenu,
                        ),
                      ),
              ),
            ),
            // DecoratedBox (no Container): el borde se pinta encima sin
            // quitarle alto a las zonas táctiles, que deben medir 48.
            Positioned(
              top: top,
              left: 0,
              right: 0,
              height: _rowHeight,
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: BoxDecoration(border: Border(bottom: border)),
                child: Material(
                  color: scheme.surfaceContainerHighest,
                  child: Row(
                    children: [
                      for (final c in TableColumn.values)
                        InkWell(
                          key: Key('grid-header-${c.name}'),
                          onTap: () => onSort(c),
                          child: SizedBox(
                            width: _width(c),
                            height: double.infinity,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              child: Row(
                                mainAxisAlignment: c == TableColumn.amount
                                    ? MainAxisAlignment.end
                                    : MainAxisAlignment.start,
                                children: [
                                  Flexible(
                                    child: Text(
                                      c.label,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelLarge,
                                    ),
                                  ),
                                  if (sort.column == c)
                                    Icon(
                                      sort.ascending
                                          ? Icons.arrow_upward
                                          : Icons.arrow_downward,
                                      size: 16,
                                      semanticLabel: sort.ascending
                                          ? 'ascendente'
                                          : 'descendente',
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.tx,
    required this.shaded,
    required this.border,
    required this.onCell,
    required this.onMenu,
  });

  final TransactionView tx;
  final bool shaded;
  final BorderSide border;
  final void Function(TransactionView, TableColumn) onCell;
  final ValueChanged<TransactionView> onMenu;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onSurfaceVariant,
    );
    final isMove = tx.type.showsPlainAmount;

    Widget text(String? value) => EmojiText(
      value ?? '—',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: value == null ? muted : theme.textTheme.bodyMedium,
    );

    Widget content(TableColumn c) => switch (c) {
      TableColumn.date => text(DateLabels.numeric(tx.date)),
      TableColumn.type => text(tx.type.label),
      TableColumn.category => switch ((
        tx.categoryName,
        transactionDrawing(tx.type, isSavings: tx.isSavings),
      )) {
        // Una transferencia o un pago no tiene categoría: se ve con el mismo
        // dibujo que en Movimientos y el nombre de su tipo.
        (null, final drawing?) => EmojiText(
          tx.type.label,
          leading: drawing,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodyMedium,
        ),
        (null, null) => text(null),
        (final name?, _) => text('${tx.categoryEmoji ?? ''} $name'.trim()),
      },
      TableColumn.description => text(
        tx.description?.isEmpty ?? true ? null : tx.description,
      ),
      TableColumn.account => text(tx.accountCell),
      TableColumn.card => text(tx.cardCell),
      TableColumn.amount => Align(
        alignment: Alignment.centerRight,
        child: MoneyText(
          isMove ? tx.amount : tx.effect,
          tone: isMove ? MoneyTone.neutral : MoneyTone.signed,
          style: theme.textTheme.bodyMedium,
        ),
      ),
    };

    return Material(
      color: shaded ? scheme.surfaceContainerLow : scheme.surface,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(border: Border(bottom: border)),
        child: Row(
          children: [
            for (final c in TableColumn.values)
              InkWell(
                key: Key('grid-cell-${tx.id}-${c.name}'),
                onTap: () => onCell(tx, c),
                onLongPress: () => onMenu(tx),
                child: SizedBox(
                  width: _width(c),
                  height: double.infinity,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: content(c),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Importaciones hechas, con la opción de deshacer cada una.
class _ImportHistory extends ConsumerWidget {
  const _ImportHistory();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final batches = ref.watch(importBatchesProvider).value ?? const [];
    final text = Theme.of(context).textTheme;
    return SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Importaciones', style: text.titleLarge),
          ),
          if (batches.isEmpty)
            const ListTile(title: Text('Todavía no has importado archivos.')),
          for (final b in batches)
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: Text(b.fileName),
              subtitle: Text(
                '${_count(b.rowCount)} · '
                '${MaterialLocalizations.of(context).formatShortDate(b.createdAt)}'
                '${b.isUndone ? ' · deshecha' : ''}',
              ),
              trailing: b.isUndone
                  ? null
                  : TextButton(
                      onPressed: () => unawaited(() async {
                        final ok = await confirmAction(
                          context,
                          title: '¿Deshacer esta importación?',
                          message:
                              'Se eliminarán los ${_count(b.rowCount)} que '
                              'entraron desde "${b.fileName}" y los saldos '
                              'volverán a como estaban. Si después editaste '
                              'alguno, también se eliminará.',
                          confirmLabel: 'Deshacer',
                          destructive: true,
                        );
                        if (!ok) return;
                        try {
                          await ref.read(importRepositoryProvider).undo(b.id);
                        } on Object catch (e) {
                          if (context.mounted) showErrorSnack(context, e);
                        }
                      }()),
                      child: const Text('Deshacer'),
                    ),
            ),
        ],
      ),
    );
  }
}

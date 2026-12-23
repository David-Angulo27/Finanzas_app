import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/ledger/transaction_filter.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/list_entrance.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import 'transaction_actions.dart';
import 'transaction_editor.dart';
import 'transaction_filter_bar.dart';
import 'transaction_tile.dart';

/// Historial central: búsqueda + filtros combinables sobre todos los
/// movimientos. Tocar uno abre la edición completa; mantenerlo presionado,
/// la edición rápida.
class TransactionsPage extends ConsumerStatefulWidget {
  const TransactionsPage({super.key});

  @override
  ConsumerState<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends ConsumerState<TransactionsPage> {
  final _search = TextEditingController();
  var _filter = const TransactionFilter();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _setFilter(TransactionFilter filter) => setState(() => _filter = filter);

  void _clearAll() {
    _search.clear();
    _setFilter(const TransactionFilter());
  }

  @override
  Widget build(BuildContext context) {
    final txs = ref.watch(transactionsProvider);
    final today = ref.today;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: const Text('Movimientos'),
        large: true,
        header: switch (txs) {
          AsyncData(:final value) when value.isNotEmpty => _searchAndFilters(
            value,
            today,
          ),
          _ => null,
        },
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Registrar movimiento',
        onPressed: () => unawaited(showTransactionEditor(context)),
        child: const Icon(Icons.add),
      ),
      body: switch (txs) {
        AsyncData(:final value) when value.isEmpty => const SafeArea(
          bottom: false,
          child: EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Sin movimientos',
            message:
                'Toca + para registrar tu primer gasto, ingreso o '
                'transferencia.',
          ),
        ),
        AsyncData(:final value) => _buildHistory(context, value, today),
        AsyncError(:final error) => SafeArea(
          bottom: false,
          child: EmptyState(
            key: const Key('transactions-error'),
            icon: Icons.error_outline,
            title: 'No se pudieron mostrar tus movimientos',
            message: errorMessage(error),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  /// Buscador y filtros: fijos bajo el título, sobre el mismo vidrio.
  Widget _searchAndFilters(List<TransactionView> all, LocalDate today) {
    final results = _filter.apply(all);
    final currencies = {for (final t in all) t.currencyCode};
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: TextField(
            key: const Key('history-search'),
            controller: _search,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Buscar: restaurante, Nequi, Netflix, 45.000…',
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
          today: today,
          currencies: currencies,
          onChanged: _setFilter,
        ),
        if (!_filter.isEmpty)
          FilterResultSummary(
            count: results.length,
            summaries: TransactionSummary.of(results),
            onClear: _clearAll,
          ),
      ],
    );
  }

  Widget _buildHistory(
    BuildContext context,
    List<TransactionView> all,
    LocalDate today,
  ) {
    final theme = Theme.of(context);
    final results = _filter.apply(all);

    return results.isEmpty
        ? SafeArea(
            bottom: false,
            child: EmptyState(
              icon: Icons.search_off,
              title: 'Sin resultados',
              message: 'Prueba con otra palabra o quita algún filtro.',
              action: TextButton(
                onPressed: _clearAll,
                child: const Text('Quitar búsqueda y filtros'),
              ),
            ),
          )
        : ListEntrance(
            child: PageListView.builder(
              padding: pageInsets(context, const EdgeInsets.only(bottom: 88)),
              itemCount: results.length,
              itemBuilder: (context, i) {
                final tx = results[i];
                final newDay = i == 0 || results[i - 1].date != tx.date;
                final tile = TransactionTile(
                  tx: tx,
                  onTap: () =>
                      unawaited(showTransactionEditor(context, existing: tx)),
                  onLongPress: () => unawaited(showQuickEdit(context, ref, tx)),
                );
                final row = newDay
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (i > 0)
                            const Padding(
                              padding: EdgeInsets.only(top: 4),
                              child: RowDivider(
                                indent: RowDivider.avatarIndent,
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                            child: Text(
                              DateLabels.header(tx.date, today: today),
                              style: theme.textTheme.labelLarge?.copyWith(
                                color: theme.colorScheme.secondary,
                              ),
                            ),
                          ),
                          tile,
                        ],
                      )
                    : Column(
                        children: [
                          const RowDivider(indent: RowDivider.avatarIndent),
                          tile,
                        ],
                      );
                return EntranceItem(index: i, child: row);
              },
            ),
          );
  }
}

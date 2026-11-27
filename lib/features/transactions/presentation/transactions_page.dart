import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/ledger/transaction_filter.dart';
import '../../../shared/widgets/empty_state.dart';
import 'transaction_actions.dart';
import 'transaction_editor.dart';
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
      appBar: AppBar(title: const Text('Movimientos')),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Registrar movimiento',
        onPressed: () => unawaited(showTransactionEditor(context)),
        child: const Icon(Icons.add),
      ),
      body: switch (txs) {
        AsyncData(:final value) when value.isEmpty => const EmptyState(
          icon: Icons.receipt_long_outlined,
          title: 'Sin movimientos',
          message:
              'Toca + para registrar tu primer gasto, ingreso o '
              'transferencia.',
        ),
        AsyncData(:final value) => _buildHistory(context, value, today),
        AsyncError(:final error) => Center(child: Text('Error: $error')),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _buildHistory(
    BuildContext context,
    List<TransactionView> all,
    LocalDate today,
  ) {
    final theme = Theme.of(context);
    final results = _filter.apply(all);
    final currencies = {for (final t in all) t.currencyCode};

    return Column(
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
              border: const OutlineInputBorder(),
            ),
            onChanged: (q) => _setFilter(_filter.copyWith(query: q)),
          ),
        ),
        _FilterBar(
          filter: _filter,
          today: today,
          currencies: currencies,
          onChanged: _setFilter,
        ),
        if (!_filter.isEmpty)
          _ResultSummary(
            count: results.length,
            summaries: TransactionSummary.of(results),
            onClear: _clearAll,
          ),
        Expanded(
          child: results.isEmpty
              ? EmptyState(
                  icon: Icons.search_off,
                  title: 'Sin resultados',
                  message: 'Prueba con otra palabra o quita algún filtro.',
                  action: TextButton(
                    onPressed: _clearAll,
                    child: const Text('Quitar búsqueda y filtros'),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.only(bottom: 88),
                  itemCount: results.length,
                  itemBuilder: (context, i) {
                    final tx = results[i];
                    final newDay = i == 0 || results[i - 1].date != tx.date;
                    final tile = TransactionTile(
                      tx: tx,
                      onTap: () => unawaited(
                        showTransactionEditor(context, existing: tx),
                      ),
                      onLongPress: () =>
                          unawaited(showQuickEdit(context, ref, tx)),
                    );
                    if (!newDay) return tile;
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// "12 movimientos · Gastos $350.000 · Ingresos $2.000.000", por moneda.
class _ResultSummary extends StatelessWidget {
  const _ResultSummary({
    required this.count,
    required this.summaries,
    required this.onClear,
  });

  final int count;
  final List<TransactionSummary> summaries;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 0),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  count == 1 ? '1 movimiento' : '$count movimientos',
                  key: const Key('history-count'),
                  style: text.labelLarge,
                ),
                for (final s in summaries)
                  if (!s.expense.isZero || !s.income.isZero)
                    Text(
                      [
                        if (!s.expense.isZero)
                          'Gastos ${MoneyFormatter.format(s.expense)}',
                        if (!s.income.isZero)
                          'Ingresos ${MoneyFormatter.format(s.income)}',
                      ].join(' · '),
                      style: text.bodySmall,
                    ),
              ],
            ),
          ),
          TextButton(onPressed: onClear, child: const Text('Limpiar')),
        ],
      ),
    );
  }
}

/// Fila de filtros desplazable. Cada chip abre su selector.
class _FilterBar extends ConsumerWidget {
  const _FilterBar({
    required this.filter,
    required this.today,
    required this.currencies,
    required this.onChanged,
  });

  final TransactionFilter filter;
  final LocalDate today;
  final Set<String> currencies;
  final ValueChanged<TransactionFilter> onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = [
      for (final b
          in ref.watch(accountBalancesProvider).value ??
              const <AccountBalance>[])
        b.account,
    ];
    final categories =
        ref.watch(categoriesProvider).value ?? const <Category>[];
    final debitCards =
        ref.watch(debitCardsProvider).value ?? const <DebitCard>[];

    String countLabel(String base, int n) => n == 0 ? base : '$base ($n)';

    final chips = <Widget>[
      FilterChip(
        label: Text(_dateLabel()),
        selected: filter.from != null || filter.to != null,
        onSelected: (_) => unawaited(_pickDate(context)),
      ),
      FilterChip(
        label: Text(countLabel('Tipo', filter.types.length)),
        selected: filter.types.isNotEmpty,
        onSelected: (_) => unawaited(() async {
          final picked = await _pickMany<TransactionType>(
            context,
            title: 'Tipo de movimiento',
            options: [for (final t in TransactionType.values) (t, t.label)],
            selected: filter.types,
          );
          if (picked != null) onChanged(filter.copyWith(types: picked));
        }()),
      ),
      FilterChip(
        label: Text(countLabel('Categoría', filter.categoryIds.length)),
        selected: filter.categoryIds.isNotEmpty,
        onSelected: (_) => unawaited(() async {
          final sorted = [...categories]
            ..sort((a, b) => a.kind.index.compareTo(b.kind.index));
          final picked = await _pickMany<String>(
            context,
            title: 'Categoría',
            options: [
              for (final c in sorted)
                (
                  c.id,
                  '${c.emoji} ${c.name}'
                      '${c.kind == CategoryKind.income ? ' (ingreso)' : ''}',
                ),
            ],
            selected: filter.categoryIds,
          );
          if (picked != null) onChanged(filter.copyWith(categoryIds: picked));
        }()),
      ),
      FilterChip(
        label: Text(countLabel('Cuenta o tarjeta', filter.accountIds.length)),
        selected: filter.accountIds.isNotEmpty,
        onSelected: (_) => unawaited(() async {
          final picked = await _pickMany<String>(
            context,
            title: 'Cuenta o tarjeta de crédito',
            options: [
              for (final a in accounts)
                (
                  a.id,
                  '${a.name} · ${a.kind.label}'
                      '${a.isArchived ? ' (archivada)' : ''}',
                ),
            ],
            selected: filter.accountIds,
          );
          if (picked != null) onChanged(filter.copyWith(accountIds: picked));
        }()),
      ),
      if (debitCards.isNotEmpty)
        FilterChip(
          label: Text(countLabel('Tarjeta débito', filter.debitCardIds.length)),
          selected: filter.debitCardIds.isNotEmpty,
          onSelected: (_) => unawaited(() async {
            final picked = await _pickMany<String>(
              context,
              title: 'Tarjeta débito',
              options: [for (final c in debitCards) (c.id, c.label)],
              selected: filter.debitCardIds,
            );
            if (picked != null) {
              onChanged(filter.copyWith(debitCardIds: picked));
            }
          }()),
        ),
      if (currencies.length > 1)
        FilterChip(
          label: Text(filter.currencyCode ?? 'Moneda'),
          selected: filter.currencyCode != null,
          onSelected: (_) => unawaited(() async {
            final picked = await _pickMany<String>(
              context,
              title: 'Moneda',
              options: [for (final c in currencies) (c, c)],
              selected: {?filter.currencyCode},
              single: true,
            );
            if (picked != null) {
              onChanged(
                filter.copyWith(currencyCode: () => picked.firstOrNull),
              );
            }
          }()),
        ),
      FilterChip(
        label: Text(_amountLabel()),
        selected: filter.minAmount != null || filter.maxAmount != null,
        onSelected: (_) => unawaited(_pickAmount(context, ref)),
      ),
    ];

    return SizedBox(
      height: 48,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: chips.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (_, i) => Center(child: chips[i]),
      ),
    );
  }

  String _dateLabel() {
    final from = filter.from;
    final to = filter.to;
    if (from == null && to == null) return 'Fecha';
    String f(LocalDate d) => DateLabels.short(d, today: today);
    if (from != null && to != null) {
      final month = YearMonth.of(from);
      if (from == month.first && to == month.last) {
        return DateLabels.monthYear(month);
      }
      return '${f(from)} – ${f(to)}';
    }
    return from != null ? 'Desde ${f(from)}' : 'Hasta ${f(to!)}';
  }

  String _amountLabel() {
    final min = filter.minAmount;
    final max = filter.maxAmount;
    String f(Money m) => MoneyFormatter.format(m);
    if (min == null && max == null) return 'Importe';
    if (min != null && max != null) return '${f(min)} – ${f(max)}';
    return min != null ? 'Desde ${f(min)}' : 'Hasta ${f(max!)}';
  }

  Future<void> _pickDate(BuildContext context) async {
    final thisMonth = YearMonth.of(today);
    final presets = <(String, LocalDate?, LocalDate?)>[
      ('Este mes', thisMonth.first, thisMonth.last),
      ('Mes anterior', thisMonth.previous.first, thisMonth.previous.last),
      ('Últimos 30 días', today.addDays(-29), today),
      ('Este año', LocalDate(today.year, 1, 1), LocalDate(today.year, 12, 31)),
    ];
    final choice = await showModalBottomSheet<Object>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final p in presets)
              ListTile(
                title: Text(p.$1),
                onTap: () => Navigator.of(context).pop(p),
              ),
            ListTile(
              leading: const Icon(Icons.date_range_outlined),
              title: const Text('Elegir fechas…'),
              onTap: () => Navigator.of(context).pop('range'),
            ),
            if (filter.from != null || filter.to != null)
              ListTile(
                leading: const Icon(Icons.close),
                title: const Text('Cualquier fecha'),
                onTap: () => Navigator.of(context).pop('clear'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case (String _, final LocalDate? from, final LocalDate? to):
        onChanged(filter.copyWith(from: () => from, to: () => to));
      case 'clear':
        onChanged(filter.copyWith(from: () => null, to: () => null));
      case 'range':
        final range = await showDateRangePicker(
          context: context,
          firstDate: DateTime(2000),
          lastDate: today.addDays(366).toDateTime(),
          initialDateRange: filter.from != null && filter.to != null
              ? DateTimeRange(
                  start: filter.from!.toDateTime(),
                  end: filter.to!.toDateTime(),
                )
              : null,
        );
        if (range != null) {
          onChanged(
            filter.copyWith(
              from: () => LocalDate.fromDateTime(range.start),
              to: () => LocalDate.fromDateTime(range.end),
            ),
          );
        }
    }
  }

  Future<void> _pickAmount(BuildContext context, WidgetRef ref) async {
    final code =
        filter.currencyCode ??
        filter.minAmount?.currencyCode ??
        filter.maxAmount?.currencyCode ??
        ref.read(profileProvider).value?.mainCurrencyCode ??
        Currencies.cop.code;
    final currency = Currencies.byCode(code);
    final result = await showDialog<(Money?, Money?)>(
      context: context,
      builder: (context) => _AmountRangeDialog(
        currency: currency,
        min: filter.minAmount,
        max: filter.maxAmount,
      ),
    );
    if (result == null) return;
    onChanged(
      filter.copyWith(minAmount: () => result.$1, maxAmount: () => result.$2),
    );
  }
}

/// Selector de varias opciones (o una, con [single]). Devuelve `null` si se
/// cancela; un conjunto vacío quita el filtro.
Future<Set<T>?> _pickMany<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  required Set<T> selected,
  bool single = false,
}) => showModalBottomSheet<Set<T>>(
  context: context,
  isScrollControlled: true,
  showDragHandle: true,
  builder: (context) {
    var current = {...selected};
    return StatefulBuilder(
      builder: (context, setState) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(title, style: Theme.of(context).textTheme.titleLarge),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final (value, label) in options)
                      FilterChip(
                        label: Text(label),
                        selected: current.contains(value),
                        onSelected: (on) => setState(() {
                          if (single) current = {};
                          on ? current.add(value) : current.remove(value);
                        }),
                      ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Row(
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(<T>{}),
                    child: const Text('Quitar filtro'),
                  ),
                  const Spacer(),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(current),
                    child: const Text('Aplicar'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  },
);

class _AmountRangeDialog extends StatefulWidget {
  const _AmountRangeDialog({required this.currency, this.min, this.max});

  final Currency currency;
  final Money? min;
  final Money? max;

  @override
  State<_AmountRangeDialog> createState() => _AmountRangeDialogState();
}

class _AmountRangeDialogState extends State<_AmountRangeDialog> {
  late final _min = TextEditingController(text: _text(widget.min));
  late final _max = TextEditingController(text: _text(widget.max));
  String? _error;

  String _text(Money? m) =>
      m == null ? '' : MoneyFormatter.format(m, withSymbol: false);

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Money? _parse(TextEditingController c) => c.text.trim().isEmpty
      ? null
      : MoneyFormatter.tryParse(c.text, widget.currency);

  void _apply() {
    final min = _parse(_min);
    final max = _parse(_max);
    if ((_min.text.trim().isNotEmpty && min == null) ||
        (_max.text.trim().isNotEmpty && max == null)) {
      setState(() => _error = 'Escribe importes válidos.');
      return;
    }
    if (min != null && max != null && min > max) {
      setState(() => _error = 'El mínimo no puede ser mayor que el máximo.');
      return;
    }
    Navigator.of(context).pop((min, max));
  }

  @override
  Widget build(BuildContext context) {
    final formatter = MoneyInputFormatter(
      maxDecimals: widget.currency.minorUnits,
    );
    InputDecoration deco(String label) => InputDecoration(
      labelText: label,
      prefixText: '${widget.currency.symbol} ',
    );
    return AlertDialog(
      title: Text('Importe en ${widget.currency.code}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('amount-min'),
            controller: _min,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [formatter],
            decoration: deco('Desde'),
          ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('amount-max'),
            controller: _max,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [formatter],
            decoration: deco('Hasta'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop((null, null)),
          child: const Text('Quitar'),
        ),
        FilledButton(onPressed: _apply, child: const Text('Aplicar')),
      ],
    );
  }
}

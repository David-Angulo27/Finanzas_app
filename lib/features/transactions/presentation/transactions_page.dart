import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../core/date_labels.dart';
import '../../../shared/widgets/empty_state.dart';
import 'transaction_editor.dart';
import 'transaction_tile.dart';

/// Modo aplicación: lista de movimientos agrupados por día. Tocar un
/// movimiento abre la edición rápida. (Búsqueda y filtros: Fase 5.)
class TransactionsPage extends ConsumerWidget {
  const TransactionsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
        AsyncData(:final value) => ListView.builder(
          padding: const EdgeInsets.only(bottom: 88),
          itemCount: value.length,
          itemBuilder: (context, i) {
            final tx = value[i];
            final newDay = i == 0 || value[i - 1].date != tx.date;
            final tile = TransactionTile(
              tx: tx,
              onTap: () =>
                  unawaited(showTransactionEditor(context, existing: tx)),
            );
            if (!newDay) return tile;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
                  child: Text(
                    DateLabels.header(tx.date, today: today),
                    style: Theme.of(context).textTheme.labelLarge?.copyWith(
                      color: Theme.of(context).colorScheme.secondary,
                    ),
                  ),
                ),
                tile,
              ],
            );
          },
        ),
        AsyncError(:final error) => Center(child: Text('Error: $error')),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

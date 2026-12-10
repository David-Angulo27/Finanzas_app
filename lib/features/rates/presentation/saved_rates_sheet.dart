import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/exchange_rate.dart';
import '../../../domain/rates/saved_rates.dart';
import '../../../shared/widgets/dialogs.dart';

/// Elige (o borra) una tasa de cambio guardada entre dos monedas.
Future<ExchangeRate?> showExchangeRatesSheet(
  BuildContext context, {
  required String base,
  required String quote,
}) => showSoftSheet<ExchangeRate>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _RatesSheet(
    title: 'Tasas guardadas',
    empty: 'Todavía no hay. Las tasas que uses quedan aquí.',
    rows: (ref) => [
      for (final r
          in ref.watch(exchangeRatesProvider).value ??
              const <SavedExchangeRate>[])
        if (r.rate.isFor(base, quote)) ExchangeRateTile(r, canChoose: true),
    ],
  ),
);

/// Elige (o borra) una tasa de interés guardada.
Future<SavedInterestRate?> showInterestRatesSheet(BuildContext context) =>
    showSoftSheet<SavedInterestRate>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _RatesSheet(
        title: 'Tasas guardadas',
        empty: 'Todavía no hay. Las tasas que uses quedan aquí.',
        rows: (ref) => [
          for (final r
              in ref.watch(interestRatesProvider).value ??
                  const <SavedInterestRate>[])
            InterestRateTile(r, canChoose: true),
        ],
      ),
    );

class _RatesSheet extends ConsumerWidget {
  const _RatesSheet({
    required this.title,
    required this.empty,
    required this.rows,
  });

  final String title;
  final String empty;
  final List<Widget> Function(WidgetRef ref) rows;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tiles = rows(ref);
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 16),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
          child: Text(title, style: Theme.of(context).textTheme.titleLarge),
        ),
        if (tiles.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(empty),
          ),
        ...tiles,
      ],
    );
  }
}

/// "Usada el 3 dic".
String _usedOn(DateTime when, LocalDate today) {
  final label = DateLabels.short(LocalDate.fromDateTime(when), today: today);
  return switch (label) {
    'Hoy' || 'Ayer' => 'Usada ${label.toLowerCase()}',
    _ => 'Usada el $label',
  };
}

Future<void> _confirmDelete(
  BuildContext context,
  String label,
  Future<void> Function() delete,
) async {
  final ok = await confirmAction(
    context,
    title: '¿Borrar esta tasa?',
    message: '$label\n\nLo que ya registraste con ella no cambia.',
    confirmLabel: 'Borrar',
    destructive: true,
  );
  if (!ok) return;
  try {
    await delete();
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

class ExchangeRateTile extends ConsumerWidget {
  const ExchangeRateTile(this.saved, {this.canChoose = false, super.key});

  final SavedExchangeRate saved;

  /// Al tocarla cierra el panel y la devuelve.
  final bool canChoose;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    leading: const Icon(Icons.currency_exchange_outlined),
    title: Text(saved.rate.label),
    subtitle: Text(_usedOn(saved.lastUsedAt, ref.today)),
    onTap: canChoose ? () => Navigator.of(context).pop(saved.rate) : null,
    trailing: IconButton(
      tooltip: 'Borrar tasa',
      icon: const Icon(Icons.delete_outline),
      onPressed: () {
        final repo = ref.read(ratesRepositoryProvider);
        unawaited(
          _confirmDelete(
            context,
            saved.rate.label,
            () => repo.deleteExchangeRate(saved.id),
          ),
        );
      },
    ),
  );
}

class InterestRateTile extends ConsumerWidget {
  const InterestRateTile(this.saved, {this.canChoose = false, super.key});

  final SavedInterestRate saved;
  final bool canChoose;

  @override
  Widget build(BuildContext context, WidgetRef ref) => ListTile(
    leading: const Icon(Icons.percent_outlined),
    title: Text(saved.rate.label),
    subtitle: Text(
      [_usedOn(saved.lastUsedAt, ref.today), ?saved.note].join(' · '),
      maxLines: 3,
      overflow: TextOverflow.ellipsis,
    ),
    onTap: canChoose ? () => Navigator.of(context).pop(saved) : null,
    trailing: IconButton(
      tooltip: 'Borrar tasa',
      icon: const Icon(Icons.delete_outline),
      onPressed: () {
        final repo = ref.read(ratesRepositoryProvider);
        unawaited(
          _confirmDelete(
            context,
            saved.rate.label,
            () => repo.deleteInterestRate(saved.id),
          ),
        );
      },
    ),
  );
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/card_pocket.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';

/// Pasa dinero de la cuenta al bolsillo de [card] o, si [toCard] es falso,
/// lo devuelve (D104). No es un movimiento: el saldo de la cuenta no cambia.
Future<void> showPocketSheet(
  BuildContext context, {
  required DebitCard card,
  required String currencyCode,
  required bool toCard,
}) => showSoftSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) =>
      _PocketSheet(card: card, currencyCode: currencyCode, toCard: toCard),
);

class _PocketSheet extends ConsumerStatefulWidget {
  const _PocketSheet({
    required this.card,
    required this.currencyCode,
    required this.toCard,
  });

  final DebitCard card;
  final String currencyCode;
  final bool toCard;

  @override
  ConsumerState<_PocketSheet> createState() => _PocketSheetState();
}

class _PocketSheetState extends ConsumerState<_PocketSheet> {
  final _amount = TextEditingController();
  String? _error;
  bool _saving = false;

  Currency get _currency => Currencies.byCode(widget.currencyCode);

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = MoneyFormatter.tryParse(_amount.text, _currency);
    if (amount == null || !amount.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(debitCardRepositoryProvider)
          .movePocket(widget.card.id, amount, toCard: widget.toCard);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final split = ref.watch(pocketSplitProvider(widget.card.accountId)).value;
    final limit = switch (split) {
      final PocketSplit s =>
        widget.toCard ? s.available : s.pocketOf(widget.card.id),
      null => null,
    };
    return SheetForm(
      error: _error,
      footer: FilledButton(
        key: const Key('pocket-save'),
        onPressed: _saving ? null : () => unawaited(_save()),
        child: Text(widget.toCard ? 'Pasar a la tarjeta' : 'Devolver'),
      ),
      children: [
        Text(
          widget.toCard
              ? 'Pasar a ${widget.card.label}'
              : 'Devolver a la cuenta',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          widget.toCard
              ? 'Aparta dinero de la cuenta para pagar con esta tarjeta. '
                    'El saldo total de la cuenta no cambia.'
              : 'Lo que quede en el bolsillo de la tarjeta vuelve a lo '
                    'disponible de la cuenta.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        MoneyField(
          key: const Key('pocket-amount'),
          controller: _amount,
          currency: _currency,
          autofocus: true,
          helperText: switch (limit) {
            final Money l =>
              widget.toCard
                  ? 'Disponible en la cuenta: ${MoneyFormatter.format(l)}'
                  : 'En el bolsillo: ${MoneyFormatter.format(l)}',
            null => null,
          },
          onSubmitted: (_) => unawaited(_save()),
        ),
      ],
    );
  }
}

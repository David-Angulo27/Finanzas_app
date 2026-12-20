import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../attachments/presentation/attachments_section.dart';
import '../../transactions/presentation/transaction_actions.dart';

/// Edita un ajuste de conciliación ya registrado (se crean al conciliar).
Future<void> showAdjustmentSheet(
  BuildContext context,
  TransactionView adjustment,
) => showSoftSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _AdjustmentSheet(adjustment),
);

class _AdjustmentSheet extends ConsumerStatefulWidget {
  const _AdjustmentSheet(this.adjustment);

  final TransactionView adjustment;

  @override
  ConsumerState<_AdjustmentSheet> createState() => _AdjustmentSheetState();
}

class _AdjustmentSheetState extends ConsumerState<_AdjustmentSheet> {
  late final _draft = widget.adjustment.toDraft() as AdjustmentDraft;
  late final _amount = TextEditingController(
    text: MoneyFormatter.format(_draft.amount, withSymbol: false),
  );
  late final _reason = TextEditingController(text: _draft.description);
  late bool _increase = _draft.increase;
  late LocalDate _date = _draft.date;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final amount = MoneyFormatter.tryParse(
      _amount.text,
      _draft.amount.currency,
    );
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
          .read(ledgerRepositoryProvider)
          .update(
            widget.adjustment.id,
            AdjustmentDraft(
              date: _date,
              amount: amount,
              accountId: _draft.accountId,
              increase: _increase,
              reason: _reason.text,
            ),
          );
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    try {
      final deleted = await confirmAndDeleteTransaction(
        context,
        ref,
        widget.adjustment,
      );
      if (deleted && mounted) navigator.pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: 'Guardar cambios',
        onSave: () => unawaited(_save()),
        onDelete: () => unawaited(_delete()),
        busy: _saving,
      ),
      children: [
        Text('Ajuste de conciliación', style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(widget.adjustment.mainLine.accountName),
        const SizedBox(height: 16),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Baja el saldo')),
            ButtonSegment(value: true, label: Text('Sube el saldo')),
          ],
          selected: {_increase},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _increase = s.first),
        ),
        const SizedBox(height: 12),
        MoneyField(controller: _amount, currency: _draft.amount.currency),
        const SizedBox(height: 12),
        TextField(
          controller: _reason,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Motivo',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        AttachmentsSection(transactionId: widget.adjustment.id),
        const SizedBox(height: 12),
        DateChip(
          date: _date,
          today: ref.today,
          onChanged: (d) => setState(() => _date = d),
        ),
      ],
    );
  }
}

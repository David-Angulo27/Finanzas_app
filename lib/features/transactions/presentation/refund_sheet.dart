import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../attachments/presentation/attachments_section.dart';
import 'transaction_actions.dart';

/// Registra una devolución de [original] o edita [existing] (una
/// devolución). Siempre queda ligada al gasto: nunca es un ingreso suelto.
Future<void> showRefundSheet(
  BuildContext context, {
  TransactionView? original,
  TransactionView? existing,
}) async {
  assert(original != null || existing != null);
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _RefundSheet(original: original, existing: existing),
  );
  if (result != null) {
    messenger.showSnackBar(
      SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
    );
  }
}

class _RefundSheet extends ConsumerStatefulWidget {
  const _RefundSheet({this.original, this.existing});

  final TransactionView? original;
  final TransactionView? existing;

  @override
  ConsumerState<_RefundSheet> createState() => _RefundSheetState();
}

class _RefundSheetState extends ConsumerState<_RefundSheet> {
  final _amount = TextEditingController();
  final _description = TextEditingController();
  final _files = AttachmentDrafts();
  late LocalDate _date;
  String? _accountId;
  String? _error;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  /// El gasto que se devuelve (al editar, se busca en el historial).
  TransactionView? get _original =>
      widget.original ??
      (ref.read(transactionsProvider).value ?? const [])
          .where((t) => t.id == widget.existing!.refundOfId)
          .firstOrNull;

  /// Lo que queda por devolver, sin contar esta devolución.
  Money? get _refundable {
    final original = _original;
    if (original == null) return null;
    var refunded = original.refunded ?? Money.zero(original.currencyCode);
    if (widget.existing case final e?) refunded -= e.amount;
    return original.amount - refunded;
  }

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      _date = existing.date;
      _accountId = existing.mainLine.accountId;
      _description.text = existing.description ?? '';
      _amount.text = MoneyFormatter.format(existing.amount, withSymbol: false);
      return;
    }
    final today = ref.today;
    final original = _original!;
    _date = original.date.isAfter(today) ? original.date : today;
    // Normalmente el dinero vuelve a la misma cuenta o tarjeta que pagó.
    _accountId = original.mainLine.accountId;
    if (_refundable case final r? when r.isPositive) {
      _amount.text = MoneyFormatter.format(r, withSymbol: false);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _files.dispose();
    super.dispose();
  }

  List<Account> _accountOptions(String currencyCode) => [
    for (final b
        in ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
      if (b.account.currencyCode == currencyCode &&
          (b.account.group == AccountGroup.available ||
              b.account.kind == AccountKind.creditCard) &&
          (!b.account.isArchived || b.account.id == _accountId))
        b.account,
  ];

  Future<void> _save() async {
    final original = _original;
    if (original == null || _accountId == null) return;
    final amount = MoneyFormatter.tryParse(
      _amount.text,
      Money.zero(original.currencyCode).currency,
    );
    if (amount == null || !amount.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    final draft = RefundDraft(
      date: _date,
      amount: amount,
      originalId: original.id,
      accountId: _accountId!,
      description: _description.text,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(ledgerRepositoryProvider);
    try {
      if (_isEditing) {
        await repo.update(widget.existing!.id, draft);
      } else {
        await _files.record(ref, () => repo.record(draft));
      }
      if (!mounted) return;
      Navigator.of(context).pop(
        _isEditing
            ? 'Devolución actualizada'
            : 'Devolución registrada: ${MoneyFormatter.format(amount)}',
      );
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
        widget.existing!,
      );
      if (deleted && mounted) navigator.pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(accountBalancesProvider)
      ..watch(transactionsProvider);
    final theme = Theme.of(context);
    final today = ref.today;
    final original = _original;
    if (original == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('No se encontró el gasto de esta devolución.'),
      );
    }
    final refundable = _refundable!;
    final refunded = original.amount - refundable;
    final currency = original.amount.currency;

    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: _isEditing ? 'Guardar cambios' : 'Registrar devolución',
        onSave: () => unawaited(_save()),
        onDelete: _isEditing ? () => unawaited(_delete()) : null,
        busy: _saving,
      ),
      children: [
        Text('Devolución', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: ListTile(
            leading: EmojiAvatar(original.categoryEmoji ?? '•'),
            title: Text(
              original.description ??
                  original.categoryName ??
                  original.type.label,
            ),
            subtitle: Text(
              [
                '${MoneyFormatter.format(original.amount)} · '
                    '${DateLabels.short(original.date, today: today)}',
                if (refunded.isPositive)
                  'Ya devuelto: ${MoneyFormatter.format(refunded)}',
              ].join('\n'),
            ),
          ),
        ),
        const SizedBox(height: 16),
        MoneyField(
          key: const Key('refund-amount'),
          controller: _amount,
          currency: currency,
          label: 'Importe devuelto',
          helperText: refundable.isPositive
              ? 'Puedes devolver hasta ${MoneyFormatter.format(refundable)}'
              : 'Este gasto ya se devolvió por completo.',
          autofocus: !_isEditing,
          onSubmitted: (_) => unawaited(_save()),
        ),
        if (refundable.isPositive && !_isEditing) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ActionChip(
                label: Text('Total (${MoneyFormatter.format(refundable)})'),
                onPressed: () => setState(
                  () => _amount.text = MoneyFormatter.format(
                    refundable,
                    withSymbol: false,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        AccountDropdown(
          label: 'Devuelto a',
          value: _accountId,
          options: _accountOptions(original.currencyCode),
          onChanged: (id) => setState(() => _accountId = id),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _description,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nota (opcional)',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        AttachmentsSection(transactionId: widget.existing?.id, drafts: _files),
        const SizedBox(height: 12),
        DateChip(
          date: _date,
          today: today,
          firstDate: original.date,
          onChanged: (d) => setState(() => _date = d),
        ),
        const SizedBox(height: 8),
        Text(
          'La devolución reduce el gasto de la categoría '
          '"${original.categoryName ?? original.type.label}" en el mes en '
          'que la recibes. No cuenta como ingreso.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

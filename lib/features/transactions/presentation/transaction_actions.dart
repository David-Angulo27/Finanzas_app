import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/ledger/ledger_rules.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan_payment_kind.dart';
import '../../../domain/sharing/share_summary.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../attachments/presentation/attachments_section.dart';
import '../../sharing/presentation/share_preview_page.dart';
import 'refund_sheet.dart';
import 'transaction_editor.dart';

/// Qué pasará al eliminar [tx]: se le explica al usuario antes de confirmar.
String deleteConsequences(TransactionView tx) {
  final consequence = switch (tx.type) {
    TransactionType.transfer =>
      'Las dos cuentas volverán al saldo que tenían sin esta transferencia.',
    TransactionType.cardPayment =>
      'La cuenta y la deuda de la tarjeta volverán a como estaban, y las '
          'cuotas que cubría este pago quedarán pendientes.',
    TransactionType.refund =>
      'El gasto original volverá a contar completo y el saldo de '
          '"${tx.mainLine.accountName}" se recalculará.',
    TransactionType.adjustment =>
      '"${tx.mainLine.accountName}" volverá al saldo que tenía sin este '
          'ajuste, y su conciliación quedará marcada como descuadrada.',
    TransactionType.loan || TransactionType.debtPayment =>
      'La cuenta y la deuda con la persona volverán a como estaban.',
    TransactionType.bankLoanPayment
        when tx.loanSplit?.kind == LoanPaymentKind.extra =>
      'La cuenta, lo que debes del préstamo y su cuota volverán a como '
          'estaban antes del abono.',
    TransactionType.bankLoanPayment =>
      'La cuenta y lo que debes del préstamo volverán a como estaban, y esa '
          'cuota quedará pendiente.',
    TransactionType.sharedExpense =>
      'Se quitarán también las deudas que creó con cada persona (si alguien '
          'ya pagó su parte, primero elimina ese pago).',
    _ when tx.installmentCount != null =>
      'La compra y sus ${tx.installmentCount} cuotas dejarán de contar en la '
          'deuda de la tarjeta.',
    _ =>
      'El saldo de "${tx.mainLine.accountName}" se recalculará '
          'automáticamente.',
  };
  final recurring = tx.recurringRuleId == null
      ? ''
      : '\n\nLo generó un movimiento recurrente: esa fecha no volverá a '
            'quedar pendiente. Si en realidad no se pagó, regístralo de nuevo.';
  return '${tx.type.label} de ${MoneyFormatter.format(tx.amount)}.'
      '\n\n$consequence$recurring';
}

/// Pide confirmación y elimina [tx], con "Deshacer". Devuelve `true` si se
/// eliminó. Los errores se lanzan para que quien llama los muestre.
Future<bool> confirmAndDeleteTransaction(
  BuildContext context,
  WidgetRef ref,
  TransactionView tx,
) async {
  final ok = await confirmAction(
    context,
    title: '¿Eliminar este movimiento?',
    message: deleteConsequences(tx),
    confirmLabel: 'Eliminar',
    destructive: true,
  );
  if (!ok || !context.mounted) return false;
  final repo = ref.read(ledgerRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  await repo.delete(tx.id);
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: const Text('Movimiento eliminado'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => unawaited(() async {
            try {
              await repo.undoDelete(tx.id);
            } on Object catch (e) {
              messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
            }
          }()),
        ),
      ),
    );
  return true;
}

enum _QuickAction {
  amount,
  category,
  date,
  refund,
  attachments,
  share,
  edit,
  delete,
}

/// Edición rápida (mantener presionado): cambiar importe, categoría o fecha
/// en un paso, con "Deshacer". Las reglas validan igual que en la edición
/// completa (p. ej. una compra con cuotas pagadas no cambia de importe).
Future<void> showQuickEdit(
  BuildContext context,
  WidgetRef ref,
  TransactionView tx,
) async {
  final hasCategory = LedgerRules.categoryOf(tx.toDraft()) != null;
  final today = ref.today;
  final action = await showSoftSheet<_QuickAction>(
    context: context,
    showDragHandle: true,
    // Puede ocupar más de media pantalla y desplazarse si no cabe.
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            title: Text(
              tx.description ?? tx.categoryName ?? tx.type.label,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            subtitle: Text(
              '${MoneyFormatter.format(tx.amount)} · '
              '${DateLabels.short(tx.date, today: today)} · ${tx.moneyTrail}'
              '${tx.exchange == null ? '' : '\n${tx.exchange!.label}'}',
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.attach_money),
            title: const Text('Cambiar importe'),
            onTap: () => Navigator.of(context).pop(_QuickAction.amount),
          ),
          if (hasCategory)
            ListTile(
              leading: const Icon(Icons.category_outlined),
              title: const Text('Cambiar categoría'),
              onTap: () => Navigator.of(context).pop(_QuickAction.category),
            ),
          ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: const Text('Cambiar fecha'),
            onTap: () => Navigator.of(context).pop(_QuickAction.date),
          ),
          if (LedgerRules.refundableTypes.contains(tx.type))
            ListTile(
              leading: const Icon(Icons.assignment_return_outlined),
              title: const Text('Registrar devolución'),
              subtitle: tx.refunded == null
                  ? null
                  : Text('Devuelto: ${MoneyFormatter.format(tx.refunded!)}'),
              onTap: () => Navigator.of(context).pop(_QuickAction.refund),
            ),
          ListTile(
            leading: const Icon(Icons.attach_file),
            title: const Text('Comprobantes'),
            subtitle: tx.attachmentCount == 0
                ? null
                : Text(AttachmentRules.countLabel(tx.attachmentCount)),
            onTap: () => Navigator.of(context).pop(_QuickAction.attachments),
          ),
          if (ShareRules.canShare(tx))
            ListTile(
              key: const Key('quick-share'),
              leading: const Icon(Icons.share_outlined),
              title: const Text('Compartir'),
              onTap: () => Navigator.of(context).pop(_QuickAction.share),
            ),
          ListTile(
            leading: const Icon(Icons.edit_outlined),
            title: const Text('Editar todo'),
            onTap: () => Navigator.of(context).pop(_QuickAction.edit),
          ),
          ListTile(
            leading: Icon(
              Icons.delete_outline,
              color: Theme.of(context).colorScheme.error,
            ),
            title: Text(
              'Eliminar',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
            onTap: () => Navigator.of(context).pop(_QuickAction.delete),
          ),
        ],
      ),
    ),
  );
  if (action == null || !context.mounted) return;

  final original = tx.toDraft();
  switch (action) {
    // El valor de una cuota hay que repartirlo: se cambia en su panel.
    case _QuickAction.amount
        when tx.type == TransactionType.bankLoan ||
            tx.type == TransactionType.bankLoanPayment ||
            tx.type == TransactionType.cashAdvance:
      await showTransactionEditor(context, existing: tx);
    case _QuickAction.amount:
      final amount = await askAmount(context, tx.amount);
      if (amount == null || amount == tx.amount || !context.mounted) return;
      await applyTransactionChange(
        context,
        ref,
        tx,
        original.withChanges(amount: amount),
        'Importe: ${MoneyFormatter.format(tx.amount)} → '
        '${MoneyFormatter.format(amount)}',
      );
    case _QuickAction.category:
      final category = await askCategory(
        context,
        ref,
        kind: tx.type == TransactionType.income
            ? CategoryKind.income
            : CategoryKind.expense,
        selectedId: tx.categoryId,
      );
      if (category == null ||
          category.id == tx.categoryId ||
          !context.mounted) {
        return;
      }
      await applyTransactionChange(
        context,
        ref,
        tx,
        original.withChanges(categoryId: category.id),
        'Categoría: ${category.emoji} ${category.name}',
      );
    case _QuickAction.date:
      final picked = await showSoftDatePicker(
        context: context,
        initialDate: tx.date.toDateTime(),
        firstDate: DateTime(2000),
        lastDate: today.addDays(366).toDateTime(),
      );
      if (picked == null || !context.mounted) return;
      final date = LocalDate.fromDateTime(picked);
      if (date == tx.date) return;
      await applyTransactionChange(
        context,
        ref,
        tx,
        original.withChanges(date: date),
        'Fecha: ${DateLabels.short(date, today: today)}',
      );
    case _QuickAction.refund:
      await showRefundSheet(context, original: tx);
    case _QuickAction.attachments:
      await showAttachmentsSheet(context, tx);
    case _QuickAction.share:
      // Una compra a cuotas se comparte con sus cuotas pagadas y las que
      // faltan. Se leen del repositorio: un proveedor sin pantalla que lo
      // mire queda en pausa (Riverpod 3) y no respondería.
      final plans = tx.installmentCount == null
          ? const <InstallmentPlanView>[]
          : await ref.read(cardRepositoryProvider).watchPlans().first;
      final plan = plans.where((p) => p.transactionId == tx.id).firstOrNull;
      if (!context.mounted) return;
      await showSharePreview(
        context,
        plan == null ? ShareRules.ofTransaction(tx) : ShareRules.ofPlan(plan),
        transactionId: tx.id,
      );
    case _QuickAction.edit:
      await showTransactionEditor(context, existing: tx);
    case _QuickAction.delete:
      try {
        await confirmAndDeleteTransaction(context, ref, tx);
      } on Object catch (e) {
        if (context.mounted) showErrorSnack(context, e);
      }
  }
}

/// Guarda el cambio y ofrece "Deshacer" (vuelve al borrador original).
Future<void> applyTransactionChange(
  BuildContext context,
  WidgetRef ref,
  TransactionView tx,
  TransactionDraft changed,
  String message,
) async {
  final repo = ref.read(ledgerRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  final original = tx.toDraft();
  try {
    await repo.update(tx.id, changed);
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
    return;
  }
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: EmojiText(message),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => unawaited(() async {
            try {
              await repo.update(tx.id, original);
            } on Object catch (e) {
              messenger.showSnackBar(SnackBar(content: Text(errorMessage(e))));
            }
          }()),
        ),
      ),
    );
}

/// Pide un importe positivo en la moneda de [current].
Future<Money?> askAmount(BuildContext context, Money current) =>
    showSoftDialog<Money>(
      context: context,
      builder: (_) => _AmountDialog(current: current),
    );

/// El diálogo es dueño de su controlador: se libera cuando el diálogo
/// desaparece del todo (después de la animación de cierre).
class _AmountDialog extends StatefulWidget {
  const _AmountDialog({required this.current});

  final Money current;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _controller = TextEditingController(
    text: MoneyFormatter.format(widget.current, withSymbol: false),
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final m = MoneyFormatter.tryParse(
      _controller.text,
      widget.current.currency,
    );
    Navigator.of(context).pop(m != null && m.isPositive ? m : null);
  }

  @override
  Widget build(BuildContext context) {
    final currency = widget.current.currency;
    return AlertDialog(
      title: const Text('Cambiar importe'),
      content: TextField(
        key: const Key('quick-amount'),
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [MoneyInputFormatter.forCurrency(currency)],
        style: Theme.of(context).textTheme.headlineSmall,
        decoration: InputDecoration(prefixText: '${currency.symbol} '),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Guardar')),
      ],
    );
  }
}

/// Elige una categoría activa de [kind].
Future<Category?> askCategory(
  BuildContext context,
  WidgetRef ref, {
  required CategoryKind kind,
  String? selectedId,
  String title = 'Cambiar categoría',
}) {
  final options = [
    for (final c in ref.read(categoriesProvider).value ?? const <Category>[])
      if (c.kind == kind && !c.isArchived) c,
  ];
  return showSoftSheet<Category>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in options)
                  ChoiceChip(
                    label: EmojiText('${c.emoji} ${c.name}'),
                    selected: c.id == selectedId,
                    onSelected: (_) => Navigator.of(context).pop(c),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

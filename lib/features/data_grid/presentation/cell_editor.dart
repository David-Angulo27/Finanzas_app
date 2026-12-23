import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/ledger/ledger_rules.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/ledger/transaction_table.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../transactions/presentation/transaction_actions.dart';
import '../../transactions/presentation/transaction_editor.dart';

/// Edita directamente la celda [column] de [tx]. Se guarda al confirmar,
/// con las mismas reglas que la edición completa, y se ofrece "Deshacer".
/// Lo que no se puede cambiar desde una celda abre la edición completa.
Future<void> editCell(
  BuildContext context,
  WidgetRef ref,
  TransactionView tx,
  TableColumn column,
) async {
  final original = tx.toDraft();
  final today = ref.today;
  // El aviso del cambio anterior taparía la parte baja del editor.
  ScaffoldMessenger.of(context).hideCurrentSnackBar();

  Future<void> save(TransactionDraft changed, String message) =>
      applyTransactionChange(context, ref, tx, changed, message);

  Future<void> fullEditor() => showTransactionEditor(context, existing: tx);

  switch (column) {
    case TableColumn.date:
      final picked = await showSoftDatePicker(
        context: context,
        initialDate: tx.date.toDateTime(),
        firstDate: DateTime(2000),
        lastDate: today.addDays(366).toDateTime(),
      );
      if (picked == null || !context.mounted) return;
      final date = LocalDate.fromDateTime(picked);
      if (date == tx.date) return;
      await save(
        original.withChanges(date: date),
        'Fecha: ${DateLabels.short(date, today: today)}',
      );

    // El valor de una cuota hay que repartirlo: se cambia en su panel.
    case TableColumn.amount
        when tx.type == TransactionType.bankLoan ||
            tx.type == TransactionType.bankLoanPayment ||
            tx.type == TransactionType.cashAdvance:
      await fullEditor();

    case TableColumn.amount:
      final amount = await askAmount(context, tx.amount);
      if (amount == null || amount == tx.amount || !context.mounted) return;
      await save(
        original.withChanges(amount: amount),
        'Importe: ${MoneyFormatter.format(amount)}',
      );

    case TableColumn.description:
      final text = await showSoftDialog<String>(
        context: context,
        builder: (_) =>
            _TextDialog(title: 'Descripción', initial: tx.description ?? ''),
      );
      if (text == null || text == (tx.description ?? '') || !context.mounted) {
        return;
      }
      await save(
        original.withChanges(description: text),
        text.isEmpty ? 'Descripción borrada' : 'Descripción: $text',
      );

    case TableColumn.category:
      if (tx.type == TransactionType.refund) {
        _explain(context, 'La devolución usa la categoría de su gasto.');
        return;
      }
      if (LedgerRules.categoryOf(original) == null) {
        _explain(
          context,
          'Las transferencias, los pagos y los ajustes no tienen categoría.',
        );
        return;
      }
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
      await save(
        original.withChanges(categoryId: category.id),
        'Categoría: ${category.emoji} ${category.name}',
      );

    case TableColumn.type:
      final canSwap =
          (tx.type == TransactionType.expense ||
              tx.type == TransactionType.income) &&
          (tx.installmentCount ?? 1) <= 1;
      if (!canSwap) {
        await fullEditor();
        return;
      }
      final target = tx.type == TransactionType.expense
          ? TransactionType.income
          : TransactionType.expense;
      final category = await askCategory(
        context,
        ref,
        kind: target == TransactionType.income
            ? CategoryKind.income
            : CategoryKind.expense,
        title: 'Cambiar a ${target.label.toLowerCase()}: elige la categoría',
      );
      if (category == null || !context.mounted) return;
      try {
        final changed = original.withType(target, categoryId: category.id);
        await save(changed, 'Ahora es ${target.label.toLowerCase()}');
      } on Object catch (e) {
        if (context.mounted) showErrorSnack(context, e);
      }

    case TableColumn.account:
    case TableColumn.card:
      // El cargo de una tarjeta y la tarjeta destino de un pago se cambian
      // en la edición completa.
      if (tx.type == TransactionType.cardFee ||
          !tx.type.usesGeneralEditor ||
          (column == TableColumn.card &&
              tx.type == TransactionType.cardPayment)) {
        await fullEditor();
        return;
      }
      final choice = await _pickPaymentMethod(context, ref, tx);
      if (choice == null || !context.mounted) return;
      if (choice.accountId == tx.mainLine.accountId &&
          choice.debitCardId == tx.debitCardId) {
        return;
      }
      await save(
        original.withPaymentMethod(
          accountId: choice.accountId,
          debitCardId: choice.debitCardId,
        ),
        tx.type == TransactionType.income
            ? 'Recibido en ${choice.label}'
            : 'Pagado con ${choice.label}',
      );
  }
}

void _explain(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

typedef _PaymentChoice = ({
  String accountId,
  String? debitCardId,
  String label,
});

/// Cuentas (y sus tarjetas débito) de la misma moneda que [tx] que pueden
/// pagar o recibir ese tipo de movimiento.
Future<_PaymentChoice?> _pickPaymentMethod(
  BuildContext context,
  WidgetRef ref,
  TransactionView tx,
) {
  final accounts = [
    for (final b
        in ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
      if (!b.account.isArchived &&
          !b.account.kind.isInternal &&
          b.account.currencyCode == tx.currencyCode)
        b.account,
  ];
  final cards = ref.read(debitCardsProvider).value ?? const <DebitCard>[];
  final installments = (tx.installmentCount ?? 1) > 1;
  final allowsCredit = tx.type == TransactionType.expense;
  final usesDebit = tx.type != TransactionType.income;

  final options = <_PaymentChoice>[
    for (final a in accounts)
      if (a.kind == AccountKind.creditCard
          ? allowsCredit
          : !installments &&
                // En una transferencia la cuenta de destino no puede ser
                // también la de origen.
                a.id != tx.destination?.accountId) ...[
        (accountId: a.id, debitCardId: null, label: a.name),
        if (usesDebit && a.kind.supportsDebitCards)
          for (final c in cards)
            if (c.accountId == a.id && !c.isArchived)
              (accountId: a.id, debitCardId: c.id, label: c.label),
      ],
  ];

  return showSoftSheet<_PaymentChoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              tx.type == TransactionType.income
                  ? '¿Dónde se recibió?'
                  : '¿Con qué se pagó?',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          for (final o in options)
            ListTile(
              key: Key('pay-${o.accountId}-${o.debitCardId ?? ''}'),
              contentPadding: EdgeInsets.only(
                left: o.debitCardId == null ? 20 : 48,
                right: 20,
              ),
              leading: Icon(
                o.debitCardId == null
                    ? Icons.account_balance_wallet_outlined
                    : Icons.credit_card,
              ),
              title: Text(o.label),
              selected:
                  o.accountId == tx.mainLine.accountId &&
                  o.debitCardId == tx.debitCardId,
              onTap: () => Navigator.of(context).pop(o),
            ),
        ],
      ),
    ),
  );
}

class _TextDialog extends StatefulWidget {
  const _TextDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text.trim());

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: TextField(
      key: const Key('cell-text'),
      controller: _controller,
      autofocus: true,
      maxLength: 200,
      textCapitalization: TextCapitalization.sentences,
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

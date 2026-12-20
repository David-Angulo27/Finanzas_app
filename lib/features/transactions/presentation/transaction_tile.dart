import 'package:material_ui/material_ui.dart';

import '../../../core/money/money_formatter.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan_payment_kind.dart';
import '../../../shared/emojis/hoymoni_emoji.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/large_text.dart';
import '../../../shared/widgets/money_text.dart';

/// Fila de un movimiento en listas.
class TransactionTile extends StatelessWidget {
  const TransactionTile({
    required this.tx,
    this.onTap,
    this.onLongPress,
    super.key,
  });

  final TransactionView tx;
  final VoidCallback? onTap;

  /// Edición rápida (importe, categoría, fecha).
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // Transferencias, pagos de tarjeta y préstamos mueven dinero entre
    // cuentas propias o deudas: no son ingreso ni gasto, se muestran sin
    // signo ni color.
    final isMove = tx.type.showsPlainAmount;
    final title = tx.title;
    // "Pagado con …" / "Recibido en …" / "Origen → destino".
    final subtitle = [
      if (!isMove &&
          tx.type != TransactionType.refund &&
          tx.description != null &&
          tx.categoryName != null)
        tx.categoryName!,
      // Lo que se pagó en otra moneda, antes que el resto: es lo que el
      // usuario recuerda.
      if (tx.original case final original?) MoneyFormatter.format(original),
      tx.moneyTrail,
      if (tx.loanSplit case final split?
          when split.kind == LoanPaymentKind.installment)
        '${MoneyFormatter.format(split.interest + split.insurance)} de '
            'intereses',
      if (tx.installmentCount != null) '${tx.installmentCount} cuotas',
      if (tx.sharedTotal case final total?)
        'Tu parte de ${MoneyFormatter.format(total)} entre '
            '${tx.sharedParts!.where((p) => !p.isMine || p.share.isPositive).length}',
      if (tx.refunded != null)
        'Devuelto ${MoneyFormatter.format(tx.refunded!)}',
    ].join(' · ');
    final avatar = switch (tx.type) {
      TransactionType.cardPayment => EmojiAvatar.drawing(
        HoymoniEmoji.cuotaManejo,
      ),
      TransactionType.bankLoan || TransactionType.bankLoanPayment =>
        EmojiAvatar.drawing(HoymoniEmoji.banco),
      TransactionType.adjustment => CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: const Icon(Icons.tune),
      ),
      TransactionType.loan ||
      TransactionType.debtPayment => EmojiAvatar.drawing(HoymoniEmoji.prestamo),
      _ when isMove => EmojiAvatar.drawing(HoymoniEmoji.transferencia),
      _ => EmojiAvatar(tx.categoryEmoji ?? '•'),
    };

    final slots = amountSlots(
      context,
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      amount: MoneyText(
        isMove ? tx.amount : tx.effect,
        tone: isMove ? MoneyTone.neutral : MoneyTone.signed,
        showPlus: !isMove,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      leading: avatar,
      title: Row(
        children: [
          Flexible(
            child: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (tx.attachmentCount > 0) _Clip(tx.attachmentCount),
        ],
      ),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
    );
  }
}

/// Tiene comprobantes: un clip junto al nombre, con cuántos si hay varios.
class _Clip extends StatelessWidget {
  const _Clip(this.count);

  final int count;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Semantics(
      label: AttachmentRules.countLabel(count),
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.only(left: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.attach_file, size: 16, color: color),
            if (count > 1)
              Text(
                '$count',
                style: theme.textTheme.labelMedium?.copyWith(color: color),
              ),
          ],
        ),
      ),
    );
  }
}

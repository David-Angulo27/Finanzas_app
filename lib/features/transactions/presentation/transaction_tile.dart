import 'package:material_ui/material_ui.dart';

import '../../../core/money/money_formatter.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan_payment_kind.dart';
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
    final title = switch (tx.type) {
      TransactionType.refund || TransactionType.adjustment =>
        tx.type.label + (tx.description == null ? '' : ': ${tx.description}'),
      // Su categoría es solo la de los intereses.
      TransactionType.bankLoanPayment =>
        tx.description ??
            (tx.loanSplit?.kind == LoanPaymentKind.extra
                ? LoanPaymentKind.extra.label
                : tx.type.label),
      _ => tx.description ?? tx.categoryName ?? tx.type.label,
    };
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
      if (tx.attachmentCount > 0)
        tx.attachmentCount == 1
            ? '1 comprobante'
            : '${tx.attachmentCount} comprobantes',
    ].join(' · ');
    final icon = switch (tx.type) {
      TransactionType.cardPayment => Icons.credit_score_outlined,
      TransactionType.bankLoan ||
      TransactionType.bankLoanPayment => Icons.account_balance_outlined,
      TransactionType.adjustment => Icons.tune,
      TransactionType.loan ||
      TransactionType.debtPayment => Icons.handshake_outlined,
      _ when isMove => Icons.swap_horiz,
      _ => null,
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
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: icon != null
            ? Icon(icon)
            : Text(
                tx.categoryEmoji ?? '•',
                style: const TextStyle(fontSize: 20),
              ),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
    );
  }
}

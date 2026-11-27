import 'package:material_ui/material_ui.dart';

import '../../../domain/ledger/transaction.dart';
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
    // Transferencias y pagos de tarjeta mueven dinero entre cuentas propias:
    // no son ingreso ni gasto, se muestran sin signo ni color.
    final isMove =
        tx.type == TransactionType.transfer ||
        tx.type == TransactionType.cardPayment;
    final title = tx.description ?? tx.categoryName ?? tx.type.label;
    // "Pagado con …" / "Recibido en …" / "Origen → destino".
    final subtitle = [
      if (!isMove && tx.description != null && tx.categoryName != null)
        tx.categoryName!,
      tx.moneyTrail,
      if (tx.installmentCount != null) '${tx.installmentCount} cuotas',
    ].join(' · ');

    return ListTile(
      onTap: onTap,
      onLongPress: onLongPress,
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: isMove
            ? Icon(
                tx.type == TransactionType.cardPayment
                    ? Icons.credit_score_outlined
                    : Icons.swap_horiz,
              )
            : Text(
                tx.categoryEmoji ?? '•',
                style: const TextStyle(fontSize: 20),
              ),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: MoneyText(
        isMove ? tx.amount : tx.effect,
        tone: isMove ? MoneyTone.neutral : MoneyTone.signed,
        showPlus: !isMove,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }
}

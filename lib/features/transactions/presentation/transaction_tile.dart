import 'package:material_ui/material_ui.dart';

import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/money_text.dart';

/// Fila de un movimiento en listas.
class TransactionTile extends StatelessWidget {
  const TransactionTile({required this.tx, this.onTap, super.key});

  final TransactionView tx;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isTransfer = tx.type == TransactionType.transfer;
    final title =
        tx.description ??
        tx.categoryName ??
        (isTransfer ? 'Transferencia' : tx.type.label);
    final subtitle = isTransfer
        ? '${tx.source?.accountName ?? '?'} → ${tx.destination?.accountName ?? '?'}'
        : [
            if (tx.description != null && tx.categoryName != null)
              tx.categoryName!,
            tx.lines.first.accountName,
          ].join(' · ');

    return ListTile(
      onTap: onTap,
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: isTransfer
            ? const Icon(Icons.swap_horiz)
            : Text(
                tx.categoryEmoji ?? '•',
                style: const TextStyle(fontSize: 20),
              ),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: MoneyText(
        isTransfer ? tx.amount : tx.effect,
        tone: isTransfer ? MoneyTone.neutral : MoneyTone.signed,
        showPlus: !isTransfer,
        style: Theme.of(context).textTheme.titleMedium,
      ),
    );
  }
}

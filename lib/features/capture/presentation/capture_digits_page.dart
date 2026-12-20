import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../domain/accounts/account.dart';
import '../../../shared/widgets/entity_avatar.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../accounts/presentation/account_editor.dart';
import '../../accounts/presentation/debit_card_editor.dart';
import '../../cards/presentation/card_editor.dart';

/// Captura automática → Últimos 4 dígitos: con ellos se sabe de qué cuenta
/// salió cada pago.
class CaptureDigitsPage extends ConsumerWidget {
  const CaptureDigitsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final balances = ref.watch(accountBalancesProvider).value ?? const [];
    final cards = ref.watch(cardsProvider).value ?? const [];
    final debitCards = ref.watch(debitCardsProvider).value ?? const [];
    Widget digits(String? value) => Text(
      value == null ? 'Agregar' : '•• $value',
      style: theme.textTheme.bodyMedium?.copyWith(
        color: value == null ? theme.colorScheme.primary : null,
      ),
    );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Últimos 4 dígitos')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(0, 8, 0, 32)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Los mensajes de tu banco traen los últimos 4 dígitos de la '
              'tarjeta o la cuenta. Agrégalos para que cada movimiento llegue '
              'con su cuenta. Nunca escribas el número completo.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
          for (final b in balances)
            if (!b.account.isArchived &&
                b.account.kind != AccountKind.cash &&
                b.account.kind != AccountKind.creditCard &&
                !b.account.kind.isInternal) ...[
              ListTile(
                leading: EntityAvatar.of(b.account),
                title: Text(b.account.name),
                subtitle: Text(b.account.kind.label),
                trailing: digits(b.account.lastDigits),
                onTap: () => unawaited(showAccountEditor(context, existing: b)),
              ),
              for (final c in debitCards)
                if (c.accountId == b.account.id && !c.isArchived)
                  ListTile(
                    contentPadding: const EdgeInsets.only(left: 56, right: 16),
                    leading: const Icon(Icons.payment_outlined),
                    title: Text(c.name),
                    subtitle: const Text('Tarjeta débito'),
                    trailing: digits(c.lastDigits),
                    onTap: () =>
                        unawaited(showDebitCardEditor(context, existing: c)),
                  ),
            ],
          for (final c in cards)
            if (!c.account.isArchived)
              ListTile(
                leading: EntityAvatar.of(c.account),
                title: Text(c.account.name),
                subtitle: const Text('Tarjeta de crédito'),
                trailing: digits(c.account.lastDigits),
                onTap: () => unawaited(showCardEditor(context, existing: c)),
              ),
        ],
      ),
    );
  }
}

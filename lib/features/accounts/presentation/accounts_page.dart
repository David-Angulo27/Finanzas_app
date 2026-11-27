import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../domain/accounts/account.dart';
import '../../../shared/widgets/account_icon.dart';
import '../../../shared/widgets/money_text.dart';
import '../../cards/presentation/card_editor.dart';
import 'account_editor.dart';

class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balances = ref.watch(accountBalancesProvider).value ?? const [];
    bool isCard(AccountBalance b) => b.account.kind == AccountKind.creditCard;
    final active = balances
        .where((b) => !b.account.isArchived && !isCard(b))
        .toList();
    final cards = balances.where((b) => !b.account.isArchived && isCard(b));
    final archived = balances.where((b) => b.account.isArchived).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Cuentas')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(showAccountEditor(context)),
        icon: const Icon(Icons.add),
        label: const Text('Nueva cuenta'),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          for (final b in active) _AccountTile(b),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
            child: Text(
              'Tarjetas de crédito (deuda, no dinero disponible)',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          for (final b in cards) _AccountTile(b),
          ListTile(
            leading: const Icon(Icons.add_card_outlined),
            title: const Text('Agregar tarjeta de crédito'),
            onTap: () => unawaited(() async {
              final id = await showCardEditor(context);
              if (id != null && context.mounted) context.go(Routes.card(id));
            }()),
          ),
          if (archived.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
              child: Text(
                'Archivadas (su saldo sigue contando)',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
            for (final b in archived) _AccountTile(b),
          ],
        ],
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  // Las tarjetas abren su propia pantalla (cupo, cuotas, pagos).
  const _AccountTile(this.balance);

  final AccountBalance balance;

  @override
  Widget build(BuildContext context) {
    final a = balance.account;
    return ListTile(
      leading: Icon(accountIcon(a.kind)),
      title: Text(a.name),
      subtitle: Text(
        [a.kind.label, ?a.institution, a.currencyCode].join(' · '),
      ),
      trailing: MoneyText(
        balance.balance,
        tone: a.group == AccountGroup.debt ? MoneyTone.debt : MoneyTone.neutral,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      enabled: true,
      onTap: a.kind == AccountKind.creditCard
          ? () => context.go(Routes.card(a.id))
          : () => unawaited(showAccountEditor(context, existing: balance)),
    );
  }
}

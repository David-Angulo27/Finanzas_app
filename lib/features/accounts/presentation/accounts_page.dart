import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../shared/widgets/entity_avatar.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/large_text.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../cards/presentation/card_editor.dart';
import '../../loans/presentation/loan_editor.dart';
import '../../permissions/permission_flow.dart';
import '../../reconciliation/presentation/reconcile_sheet.dart';
import 'account_editor.dart';
import 'debit_card_editor.dart';

class AccountsPage extends ConsumerWidget {
  const AccountsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Las deudas con personas tienen su propia pantalla.
    final balances = (ref.watch(accountBalancesProvider).value ?? const [])
        .where((b) => !b.account.kind.isPersonDebt)
        .toList();
    final reconciliations =
        ref.watch(reconciliationsProvider).value ?? const [];
    String? reconciledLabel(Account a) =>
        lastReconciliationLabel(reconciliations, a.id, ref.today);
    final debitCards = ref.watch(debitCardsProvider).value ?? const [];
    List<DebitCard> cardsOf(Account a) =>
        debitCards.where((c) => c.accountId == a.id).toList();
    final canAddDebit = balances.any(
      (b) => !b.account.isArchived && b.account.kind.supportsDebitCards,
    );
    bool isCard(AccountBalance b) => b.account.kind == AccountKind.creditCard;
    final active = balances
        .where((b) => !b.account.isArchived && !b.account.kind.isBankDebt)
        .toList();
    final loans = balances.where(
      (b) => !b.account.isArchived && b.account.kind == AccountKind.bankLoan,
    );
    final cards = balances.where((b) => !b.account.isArchived && isCard(b));
    final archived = balances.where((b) => b.account.isArchived).toList();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Cuentas')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(showAccountEditor(context)),
        icon: const Icon(Icons.add),
        label: const Text('Nueva cuenta'),
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.only(bottom: 96)),
        children: [
          ...withDividers([
            for (final b in active) ...[
              _AccountTile(b, reconciled: reconciledLabel(b.account)),
              for (final c in cardsOf(b.account)) _DebitCardTile(c),
            ],
          ], indent: RowDivider.avatarIndent),
          if (canAddDebit)
            ListTile(
              leading: const Icon(Icons.add_card_outlined),
              title: const Text('Agregar tarjeta débito'),
              subtitle: const Text(
                'Vinculada a una cuenta bancaria o billetera',
              ),
              onTap: () => unawaited(showDebitCardEditor(context)),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
            child: Text(
              'Tarjetas de crédito (deuda, no dinero disponible)',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          ...withDividers([
            for (final b in cards)
              _AccountTile(b, reconciled: reconciledLabel(b.account)),
          ], indent: RowDivider.avatarIndent),
          ListTile(
            leading: const Icon(Icons.add_card_outlined),
            title: const Text('Agregar tarjeta de crédito'),
            onTap: () => unawaited(() async {
              final id = await showCardEditor(context);
              if (id == null || !context.mounted) return;
              // Para recordarle la fecha de pago (D72).
              await offerNotifications(context);
              if (context.mounted) context.go(Routes.card(id));
            }()),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
            child: Text(
              'Préstamos del banco',
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
          ...withDividers([
            for (final b in loans)
              _AccountTile(b, reconciled: reconciledLabel(b.account)),
          ], indent: RowDivider.avatarIndent),
          ListTile(
            key: const Key('add-loan'),
            leading: const Icon(Icons.request_quote_outlined),
            title: const Text('Agregar préstamo'),
            subtitle: const Text('De libre inversión, con cuota fija'),
            onTap: () => unawaited(() async {
              final result = await showLoanEditor(context);
              if (result == null || !context.mounted) return;
              await offerNotifications(context);
              if (context.mounted) context.go(Routes.loan(result.id));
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
            ...withDividers([
              for (final b in archived) ...[
                _AccountTile(b),
                for (final c in cardsOf(b.account)) _DebitCardTile(c),
              ],
            ], indent: RowDivider.avatarIndent),
          ],
        ],
      ),
    );
  }
}

class _AccountTile extends StatelessWidget {
  // Cada cuenta abre su propia pantalla: las tarjetas y los préstamos, la
  // suya; las demás, AccountDetailPage (D90).
  const _AccountTile(this.balance, {this.reconciled});

  final AccountBalance balance;

  /// "Conciliada: 30 nov", si alguna vez se concilió.
  final String? reconciled;

  @override
  Widget build(BuildContext context) {
    final a = balance.account;
    final slots = amountSlots(
      context,
      amount: MoneyText(
        balance.balance,
        tone: a.group == AccountGroup.debt ? MoneyTone.debt : MoneyTone.neutral,
        style: Theme.of(context).textTheme.titleMedium,
      ),
      subtitle: Text(
        [
          [
            a.kind.label,
            // Sin repetir el nombre: "Nequi" de Nequi.
            if (a.institution != a.name) ?a.institution,
            if (a.look.network?.label != a.name) ?a.look.network?.label,
            a.currencyCode,
          ].join(' · '),
          ?reconciled,
        ].join('\n'),
      ),
    );
    return ListTile(
      leading: EntityAvatar.of(a),
      title: Text(a.name),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
      enabled: true,
      onTap: switch (a.kind) {
        AccountKind.creditCard => () => context.go(Routes.card(a.id)),
        AccountKind.bankLoan => () => context.go(Routes.loan(a.id)),
        // Su propia pantalla, con el editor en la barra (D90).
        _ => () => context.go(Routes.account(a.id)),
      },
    );
  }
}

/// Tarjeta débito, sangrada bajo su cuenta: no tiene saldo propio.
class _DebitCardTile extends StatelessWidget {
  const _DebitCardTile(this.card);

  final DebitCard card;

  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: const EdgeInsets.only(left: 56, right: 16),
    dense: true,
    leading: const Icon(Icons.payment_outlined),
    title: Text(card.label),
    subtitle: Text(
      card.isArchived ? 'Tarjeta débito · archivada' : 'Tarjeta débito',
    ),
    onTap: () => unawaited(showDebitCardEditor(context, existing: card)),
  );
}

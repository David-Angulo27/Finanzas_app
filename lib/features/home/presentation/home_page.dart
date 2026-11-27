import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/budgets/budget.dart';
import '../../../domain/ledger/balance_calculator.dart';
import '../../../shared/widgets/account_icon.dart';
import '../../../shared/widgets/money_text.dart';
import '../../budgets/presentation/budgets_page.dart';
import '../../profile/presentation/avatar_view.dart';
import '../../recurring/presentation/recurring_page.dart';
import '../../transactions/presentation/transaction_editor.dart';
import '../../transactions/presentation/transaction_tile.dart';

/// Inicio: dinero disponible y deuda SIEMPRE por separado, cuentas con su
/// saldo y últimos movimientos.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).value;
    final name = profile?.displayName;
    final mainCurrency = profile?.mainCurrencyCode ?? 'COP';
    final totals = ref.watch(totalsProvider).value ?? const [];
    final balances = ref.watch(accountBalancesProvider).value ?? const [];
    final recent = (ref.watch(transactionsProvider).value ?? const [])
        .take(5)
        .toList();
    // Las tarjetas van en su propia sección: no son dinero disponible.
    final active = balances
        .where(
          (b) =>
              !b.account.isArchived && b.account.kind != AccountKind.creditCard,
        )
        .toList();
    final cards = (ref.watch(cardsProvider).value ?? const [])
        .where((c) => !c.account.isArchived)
        .toList();
    final today = ref.today;
    final pending = ref.watch(pendingOccurrencesProvider);
    // Primero los presupuestos en alerta.
    final budgets = ref.watch(budgetStatusesProvider(YearMonth.of(today)));
    final alerts = budgets.where((b) => b.level != BudgetLevel.ok).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(name == null ? 'Hola' : 'Hola, $name'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: AvatarView(
              avatarKey: profile?.avatarKey,
              displayName: name,
              radius: 18,
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(showTransactionEditor(context)),
        icon: const Icon(Icons.add),
        label: const Text('Registrar'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          _SummaryCard(totals: totals, mainCurrency: mainCurrency),
          if (pending.isNotEmpty) ...[
            const SizedBox(height: 24),
            _SectionHeader(
              title: 'Por confirmar (${pending.length})',
              action: 'Recurrentes',
              onAction: () => context.go(Routes.recurring),
            ),
            PendingOccurrencesCard(pending: pending, limit: 3),
          ],
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Presupuestos del mes',
            action: budgets.isEmpty ? 'Crear' : 'Ver todos',
            onAction: () => context.go(Routes.budgets),
          ),
          if (budgets.isEmpty)
            Card(
              child: ListTile(
                leading: const Icon(Icons.savings_outlined),
                title: const Text('Ponle un límite a lo que gastas'),
                subtitle: const Text(
                  'Por ejemplo, Alimentación: te avisa al llegar al 80 %.',
                ),
                onTap: () => context.go(Routes.budgets),
              ),
            )
          else
            Card(
              child: Column(
                children: [
                  for (final s in [
                    ...alerts,
                    ...budgets.where((b) => b.level == BudgetLevel.ok),
                  ].take(3))
                    BudgetCard(
                      status: s,
                      today: today,
                      dense: true,
                      onTap: () => context.go(Routes.budgets),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Cuentas',
            action: 'Administrar',
            onAction: () => context.go(Routes.accounts),
          ),
          Card(
            child: Column(
              children: [
                for (final b in active)
                  ListTile(
                    leading: Icon(accountIcon(b.account.kind)),
                    title: Text(b.account.name),
                    subtitle: Text(b.account.kind.label),
                    trailing: MoneyText(
                      b.balance,
                      tone: b.account.group == AccountGroup.debt
                          ? MoneyTone.debt
                          : MoneyTone.neutral,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    onTap: () => context.go(Routes.accounts),
                  ),
                if (active.isEmpty)
                  const ListTile(title: Text('No hay cuentas activas')),
              ],
            ),
          ),
          if (cards.isNotEmpty) ...[
            const SizedBox(height: 24),
            const _SectionHeader(title: 'Tarjetas de crédito'),
            Card(
              child: Column(
                children: [
                  for (final c in cards)
                    ListTile(
                      leading: const Icon(Icons.credit_card),
                      title: Text(c.account.name),
                      subtitle: Text(
                        c.debt.isZero
                            ? 'Sin deuda'
                            : c.suggestedPayment(today).isZero
                            ? 'Nada que pagar en este corte'
                            : 'Pagar ${MoneyFormatter.format(c.suggestedPayment(today))} '
                                  'al ${DateLabels.short(c.nextDue(today), today: today)}',
                      ),
                      trailing: MoneyText(
                        c.debt,
                        tone: c.debt.isZero
                            ? MoneyTone.neutral
                            : MoneyTone.debt,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      onTap: () => context.go(Routes.card(c.account.id)),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Últimos movimientos',
            action: recent.isEmpty ? null : 'Ver todos',
            onAction: () => context.go(Routes.transactions),
          ),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aún no hay movimientos. Toca "Registrar".'),
            )
          else
            Card(
              child: Column(
                children: [
                  for (final tx in recent)
                    TransactionTile(
                      tx: tx,
                      onTap: () => unawaited(
                        showTransactionEditor(context, existing: tx),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({required this.totals, required this.mainCurrency});

  final List<CurrencyTotals> totals;
  final String mainCurrency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final main =
        totals.where((t) => t.currencyCode == mainCurrency).firstOrNull ??
        CurrencyTotals(
          currencyCode: mainCurrency,
          available: Money.zero(mainCurrency),
          debt: Money.zero(mainCurrency),
          receivable: Money.zero(mainCurrency),
        );
    final others = totals.where((t) => t.currencyCode != mainCurrency);

    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Dinero disponible',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 4),
            MoneyText(
              main.available,
              style: theme.textTheme.displaySmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (!main.debt.isZero || !main.receivable.isZero) ...[
              const SizedBox(height: 16),
              Row(
                children: [
                  if (!main.debt.isZero)
                    Expanded(
                      child: _Figure(
                        label: 'Deuda',
                        money: main.debt,
                        color: colors.debt,
                      ),
                    ),
                  if (!main.receivable.isZero)
                    Expanded(
                      child: _Figure(
                        label: 'Te deben',
                        money: main.receivable,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                ],
              ),
            ],
            for (final t in others) ...[
              const SizedBox(height: 12),
              Text('En ${t.currencyCode}', style: theme.textTheme.labelMedium),
              MoneyText(t.available, style: theme.textTheme.titleMedium),
            ],
          ],
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.money, this.color});

  final String label;
  final Money money;
  final Color? color;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelMedium),
      MoneyText(
        money,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(color: color),
      ),
    ],
  );
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4, left: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

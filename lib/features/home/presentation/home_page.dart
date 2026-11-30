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
import '../../../domain/debts/debt.dart';
import '../../../domain/ledger/balance_calculator.dart';
import '../../../shared/widgets/account_icon.dart';
import '../../../shared/widgets/large_text.dart';
import '../../../shared/widgets/money_text.dart';
import '../../budgets/presentation/budgets_page.dart';
import '../../debts/presentation/people_page.dart';
import '../../profile/presentation/avatar_view.dart';
import '../../recurring/presentation/recurring_page.dart';
import '../../transactions/presentation/transaction_actions.dart';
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
    // Las tarjetas van en su propia sección: no son dinero disponible. Las
    // deudas con personas, en "Personas y deudas".
    final active = balances
        .where(
          (b) =>
              !b.account.isArchived &&
              b.account.kind != AccountKind.creditCard &&
              !b.account.kind.isPersonDebt,
        )
        .toList();
    final cards = (ref.watch(cardsProvider).value ?? const [])
        .where((c) => !c.account.isArchived)
        .toList();
    // Grupos que se muestran: los que tienen alguna cuenta en la moneda
    // principal (aunque su saldo sea cero) o saldo distinto de cero.
    final buckets = {
      for (final b in balances)
        if (b.account.currencyCode == mainCurrency &&
            b.account.kind.bucket != null &&
            (!b.account.isArchived || !b.balance.isZero))
          b.account.kind.bucket!,
    };
    final today = ref.today;
    final debts = ref.watch(debtsProvider).value ?? const <Debt>[];
    final overdueDebts = debts.where((d) => d.isOverdue(today)).length;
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
          _SummaryCard(
            totals: totals,
            mainCurrency: mainCurrency,
            buckets: buckets,
          ),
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
                  Builder(
                    builder: (context) {
                      final slots = amountSlots(
                        context,
                        subtitle: Text(b.account.kind.label),
                        amount: MoneyText(
                          b.balance,
                          tone: b.account.group == AccountGroup.debt
                              ? MoneyTone.debt
                              : MoneyTone.neutral,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      );
                      return ListTile(
                        leading: Icon(accountIcon(b.account.kind)),
                        title: Text(b.account.name),
                        subtitle: slots.subtitle,
                        trailing: slots.trailing,
                        onTap: () => context.go(Routes.accounts),
                      );
                    },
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
                    Builder(
                      builder: (context) {
                        final slots = amountSlots(
                          context,
                          subtitle: Text(
                            c.debt.isZero
                                ? 'Sin deuda'
                                : c.suggestedPayment(today).isZero
                                ? 'Nada que pagar en este corte'
                                : 'Pagar ${MoneyFormatter.format(c.suggestedPayment(today))} '
                                      'al ${DateLabels.short(c.nextDue(today), today: today)}',
                          ),
                          amount: MoneyText(
                            c.debt,
                            tone: c.debt.isZero
                                ? MoneyTone.neutral
                                : MoneyTone.debt,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        );
                        return ListTile(
                          leading: const Icon(Icons.credit_card),
                          title: Text(c.account.name),
                          subtitle: slots.subtitle,
                          trailing: slots.trailing,
                          onTap: () => context.go(Routes.card(c.account.id)),
                        );
                      },
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Personas',
            action: 'Ver todas',
            onAction: () => context.go(Routes.people),
          ),
          Card(
            child: ListTile(
              key: const Key('home-people'),
              leading: const Icon(Icons.handshake_outlined),
              title: Text(
                totalsLine(DebtRules.totals(debts)) ??
                    'Préstamos y deudas con personas',
              ),
              subtitle: overdueDebts == 0
                  ? null
                  : Text(
                      overdueDebts == 1
                          ? '1 deuda vencida'
                          : '$overdueDebts deudas vencidas',
                      style: TextStyle(
                        color: FinanceColors.of(context).warning,
                      ),
                    ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go(Routes.people),
            ),
          ),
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
                      onLongPress: () =>
                          unawaited(showQuickEdit(context, ref, tx)),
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
  const _SummaryCard({
    required this.totals,
    required this.mainCurrency,
    required this.buckets,
  });

  final List<CurrencyTotals> totals;
  final String mainCurrency;

  /// Grupos del disponible que se desglosan (Bancos, Billeteras, Efectivo).
  final Set<MoneyBucket> buckets;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final main =
        totals.where((t) => t.currencyCode == mainCurrency).firstOrNull ??
        CurrencyTotals.zero(mainCurrency);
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
            AnimatedMoneyText(
              main.available,
              style: theme.textTheme.displaySmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                fontWeight: FontWeight.w600,
              ),
            ),
            // Desglose: bancos, billeteras y efectivo suman el total (con un
            // solo grupo sería repetir la cifra).
            if (buckets.length > 1)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Row(
                  children: [
                    for (final bucket in MoneyBucket.values)
                      if (buckets.contains(bucket))
                        Expanded(
                          child: _Figure(
                            key: Key('bucket-${bucket.name}'),
                            label: bucket.label,
                            money: main.of(bucket),
                            color: theme.colorScheme.onPrimaryContainer,
                            small: true,
                          ),
                        ),
                  ],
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
  const _Figure({
    required this.label,
    required this.money,
    this.color,
    this.small = false,
    super.key,
  });

  final String label;
  final Money money;
  final Color? color;
  final bool small;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.labelMedium),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: MoneyText(
            money,
            style: (small ? text.titleMedium : text.titleLarge)?.copyWith(
              color: color,
            ),
          ),
        ),
      ],
    );
  }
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

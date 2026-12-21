import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/sharing/share_summary.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../sharing/presentation/share_preview_page.dart';
import '../../transactions/presentation/transaction_editor.dart';
import '../../transactions/presentation/transaction_tile.dart';
import 'debt_sheets.dart';

/// "Te deben $X · Debes $Y" en total, o `null` si no hay nada pendiente.
String? totalsLine(List<PersonBalance> totals) {
  final parts = [
    for (final b in totals) ...[
      if (b.owedToMe.isPositive)
        'Te deben ${MoneyFormatter.format(b.owedToMe)}',
      if (b.iOwe.isPositive) 'Debes ${MoneyFormatter.format(b.iOwe)}',
    ],
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// "Te debe $X · Le debes $Y" por moneda, o `null` si no hay nada pendiente.
String? balanceLine(List<PersonBalance>? balances) {
  final parts = [
    for (final b in balances ?? const <PersonBalance>[]) ...[
      if (b.owedToMe.isPositive) 'Te debe ${MoneyFormatter.format(b.owedToMe)}',
      if (b.iOwe.isPositive) 'Le debes ${MoneyFormatter.format(b.iOwe)}',
    ],
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}

/// Personas con las que hay deudas, y lo que se debe en cada sentido.
class PeoplePage extends ConsumerWidget {
  const PeoplePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = ref.watch(peopleProvider).value ?? const <Person>[];
    final debts = ref.watch(debtsProvider).value ?? const <Debt>[];
    final byPerson = DebtRules.byPerson(debts);
    final today = ref.today;
    final active = people.where((p) => !p.isArchived).toList();
    final archived = people.where((p) => p.isArchived).toList();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Personas y deudas')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(showDebtEditor(context)),
        icon: const Icon(Icons.add),
        label: const Text('Nueva deuda'),
      ),
      body: people.isEmpty
          ? const SafeArea(
              bottom: false,
              child: EmptyState(
                icon: Icons.handshake_outlined,
                title: 'Préstamos con personas',
                message:
                    'Registra el dinero que prestas o te prestan. Prestar no '
                    'es un gasto: el dinero pasa a "te deben" hasta que te '
                    'pagan.',
              ),
            )
          : PageListView(
              padding: pageInsets(context, const EdgeInsets.only(bottom: 96)),
              children: [
                _Totals(balances: DebtRules.totals(debts)),
                ...withDividers(indent: RowDivider.avatarIndent, [
                  for (final p in active)
                    _PersonTile(
                      person: p,
                      subtitle: balanceLine(byPerson[p.id]),
                      overdue: debts.any(
                        (d) => d.person.id == p.id && d.isOverdue(today),
                      ),
                    ),
                ]),
                if (archived.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
                    child: Text(
                      'Archivadas',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  ...withDividers(indent: RowDivider.avatarIndent, [
                    for (final p in archived)
                      _PersonTile(
                        person: p,
                        subtitle: balanceLine(byPerson[p.id]),
                        overdue: false,
                      ),
                  ]),
                ],
              ],
            ),
    );
  }
}

/// Te deben / debes en total, por moneda.
class _Totals extends StatelessWidget {
  const _Totals({required this.balances});

  final List<PersonBalance> balances;

  @override
  Widget build(BuildContext context) {
    if (balances.isEmpty) return const SizedBox.shrink();
    final colors = FinanceColors.of(context);
    final text = Theme.of(context).textTheme;
    Widget figure(String label, Money money, {Color? color}) => Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: text.labelMedium),
          MoneyText(money, style: text.titleLarge?.copyWith(color: color)),
        ],
      ),
    );
    return Card(
      margin: const EdgeInsets.all(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            for (final b in balances)
              Row(
                children: [
                  figure('Te deben', b.owedToMe),
                  figure('Debes', b.iOwe, color: colors.debt),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _PersonTile extends StatelessWidget {
  const _PersonTile({
    required this.person,
    required this.subtitle,
    required this.overdue,
  });

  final Person person;
  final String? subtitle;
  final bool overdue;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: CircleAvatar(
      child: Text(person.name.characters.first.toUpperCase()),
    ),
    title: Text(person.name),
    subtitle: Text(subtitle ?? 'Sin deudas pendientes'),
    trailing: overdue
        ? Icon(
            Icons.event_busy_outlined,
            color: FinanceColors.of(context).warning,
            semanticLabel: 'Deuda vencida',
          )
        : const Icon(Icons.chevron_right),
    onTap: () => context.go(Routes.person(person.id)),
  );
}

/// Deudas y movimientos con una persona.
class PersonPage extends ConsumerWidget {
  const PersonPage({required this.personId, super.key});

  final String personId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final person = (ref.watch(peopleProvider).value ?? const <Person>[])
        .where((p) => p.id == personId)
        .firstOrNull;
    if (person == null) {
      return const Scaffold(appBar: GlassAppBar());
    }
    final debts = [
      for (final d in ref.watch(debtsProvider).value ?? const <Debt>[])
        if (d.person.id == personId) d,
    ];
    final pending = debts.where((d) => !d.isSettled).toList();
    final settled = debts.where((d) => d.isSettled).toList();
    final debtIds = {for (final d in debts) d.id};
    final movements = [
      for (final t
          in ref.watch(transactionsProvider).value ?? const <TransactionView>[])
        if (t.lines.any((l) => debtIds.contains(l.accountId))) t,
    ];
    final today = ref.today;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: Text(person.name),
        actions: [
          PopupMenuButton<String>(
            useRootNavigator: true,
            onSelected: (action) => unawaited(
              _onAction(
                context,
                ref,
                person,
                action,
                hasDebts: debts.isNotEmpty,
              ),
            ),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: Text('Editar')),
              PopupMenuItem(
                value: 'archive',
                child: Text(person.isArchived ? 'Reactivar' : 'Archivar'),
              ),
              if (debts.isEmpty)
                const PopupMenuItem(value: 'delete', child: Text('Eliminar')),
            ],
          ),
        ],
      ),
      floatingActionButton: person.isArchived
          ? null
          : FloatingActionButton.extended(
              onPressed: () =>
                  unawaited(showDebtEditor(context, personId: personId)),
              icon: const Icon(Icons.add),
              label: const Text('Nueva deuda'),
            ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 96)),
        children: [
          if (balanceLine(DebtRules.byPerson(debts)[personId]) case final l?)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4),
              child: Text(l, style: text.titleMedium),
            ),
          if (person.note != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8, left: 4),
              child: Text(person.note!),
            ),
          for (final d in pending) _DebtCard(debt: d, today: today),
          if (pending.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('No hay deudas pendientes con esta persona.'),
            ),
          if (settled.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Saldadas', style: text.titleSmall),
            for (final d in settled) _DebtCard(debt: d, today: today),
          ],
          if (movements.isNotEmpty) ...[
            const SizedBox(height: 16),
            Text('Movimientos', style: text.titleSmall),
            Card(
              child: Column(
                children: withDividers([
                  for (final t in movements)
                    TransactionTile(
                      tx: t,
                      onTap: () => unawaited(
                        showTransactionEditor(context, existing: t),
                      ),
                    ),
                ], indent: RowDivider.avatarIndent),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    Person person,
    String action, {
    required bool hasDebts,
  }) async {
    final repo = ref.read(debtRepositoryProvider);
    try {
      switch (action) {
        case 'edit':
          await showPersonDialog(context, ref, existing: person);
        case 'archive':
          await repo.setPersonArchived(person.id, archived: !person.isArchived);
        case 'delete':
          await repo.deletePersonIfUnused(person.id);
          if (context.mounted) context.go(Routes.people);
      }
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }
}

/// Abre la vista previa para compartir la deuda (D88), con sus abonos.
class _ShareDebtButton extends ConsumerWidget {
  const _ShareDebtButton(this.debt);

  final Debt debt;

  @override
  Widget build(BuildContext context, WidgetRef ref) => IconButton(
    key: Key('share-debt-${debt.id}'),
    tooltip: 'Compartir',
    icon: const Icon(Icons.share_outlined),
    onPressed: () async {
      // Del repositorio: un proveedor sin pantalla que lo mire queda en pausa.
      final movements = await ref
          .read(ledgerRepositoryProvider)
          .watchTransactions()
          .first;
      if (!context.mounted) return;
      await showSharePreview(context, ShareRules.ofDebt(debt, movements));
    },
  );
}

class _DebtCard extends StatelessWidget {
  const _DebtCard({required this.debt, required this.today});

  final Debt debt;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceColors.of(context);
    final text = Theme.of(context).textTheme;
    final owedToMe = debt.direction == DebtDirection.owedToMe;
    final total = debt.total;
    final progress = total.isZero ? 1.0 : debt.paid.minor / total.minor;
    final overdue = debt.isOverdue(today);
    final due = debt.dueDate;

    return Card(
      child: InkWell(
        onTap: () => unawaited(showDebtEditor(context, existing: debt)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(debt.description, style: text.titleMedium),
                  ),
                  MoneyText(
                    debt.pending,
                    tone: owedToMe ? MoneyTone.neutral : MoneyTone.debt,
                    style: text.titleMedium,
                  ),
                ],
              ),
              Text(
                [
                  if (debt.isSettled)
                    '${debt.direction.label} · saldada'
                  else
                    '${debt.direction.label} · pendiente de '
                        '${MoneyFormatter.format(total)}',
                  if (due != null && !debt.isSettled)
                    '${overdue ? 'venció' : 'vence'} '
                        '${DateLabels.short(due, today: today)}',
                ].join(' · '),
                style: overdue ? TextStyle(color: colors.warning) : null,
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: progress.clamp(0, 1),
                semanticsLabel:
                    'Pagado ${MoneyFormatter.format(debt.paid)} de '
                    '${MoneyFormatter.format(total)}',
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (!debt.isSettled) ...[
                    FilledButton.tonalIcon(
                      key: Key('pay-${debt.id}'),
                      onPressed: () =>
                          unawaited(showDebtMovementSheet(context, debt: debt)),
                      icon: const Icon(Icons.payments_outlined),
                      label: Text(owedToMe ? 'Me pagó' : 'Pagar'),
                    ),
                    TextButton(
                      onPressed: () => unawaited(
                        showDebtMovementSheet(
                          context,
                          debt: debt,
                          isPayment: false,
                        ),
                      ),
                      child: Text(owedToMe ? 'Prestar más' : 'Me prestó más'),
                    ),
                  ],
                  _ShareDebtButton(debt),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

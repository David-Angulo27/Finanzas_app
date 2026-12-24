import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/debts/debt_history.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/sharing/share_summary.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../sharing/presentation/share_preview_page.dart';
import '../../transactions/presentation/transaction_editor.dart';
import 'debt_sheets.dart';

/// De dónde salió (o a dónde entró) el dinero de una deuda, en una línea
/// (D105). `null` si no se sabe.
String? debtOriginLabel(Debt debt, DebtHistory history, LocalDate today) {
  final origin = history.origin;
  if (origin == null) return null;
  final owedToMe = debt.direction == DebtDirection.owedToMe;
  final when = DateLabels.short(origin.date, today: today);
  final other = switch (origin.accountAmount) {
    final amount? => ' (${MoneyFormatter.format(amount)})',
    null => '',
  };
  return switch (history.originKind) {
    DebtOriginKind.moved => switch (origin.accountName) {
      final name? => '${owedToMe ? 'Salió de' : 'Entró a'} $name$other · $when',
      null => '${owedToMe ? 'Le prestaste' : 'Te prestó'} · $when',
    },
    DebtOriginKind.existing => 'Ya existía, no movió dinero · $when',
    DebtOriginKind.shared => [
      owedToMe
          ? 'Su parte de "${origin.concept}"'
          : 'Tu parte de "${origin.concept}"',
      if (origin.accountName case final name?)
        'pagaste con $name'
      else if (!owedToMe)
        'pagó ${debt.person.name}',
      when,
    ].join(' · '),
    DebtOriginKind.unknown => null,
  };
}

/// Pantalla de una deuda con una persona (D105): cuánto falta, con quién, de
/// qué cuenta salió el dinero y todo lo que pasó después. Solo muestra: los
/// cambios se hacen con los mismos paneles de siempre.
class DebtDetailPage extends ConsumerWidget {
  const DebtDetailPage({required this.debtId, super.key});

  final String debtId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debt = (ref.watch(debtsProvider).value ?? const <Debt>[])
        .where((d) => d.id == debtId)
        .firstOrNull;
    final txs =
        ref.watch(transactionsProvider).value ?? const <TransactionView>[];
    if (debt == null) {
      return Scaffold(
        extendBodyBehindAppBar: true,
        appBar: const GlassAppBar(title: Text('Deuda')),
        body: PageListView(
          padding: pageInsets(context, const EdgeInsets.all(24)),
          children: const [Text('Esta deuda ya no está.')],
        ),
      );
    }
    final today = ref.today;
    final history = DebtHistoryRules.of(debt, txs);
    final owedToMe = debt.direction == DebtDirection.owedToMe;
    final text = Theme.of(context).textTheme;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: Text(debt.description),
        actions: [
          IconButton(
            key: const Key('debt-detail-share'),
            tooltip: 'Compartir',
            icon: const Icon(Icons.share_outlined),
            onPressed: () => unawaited(
              showSharePreview(context, ShareRules.ofDebt(debt, txs)),
            ),
          ),
          IconButton(
            key: const Key('debt-detail-edit'),
            tooltip: 'Editar deuda',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => unawaited(showDebtEditor(context, existing: debt)),
          ),
        ],
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          _Hero(debt: debt, today: today),
          if (!debt.isSettled) ...[
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    key: Key('debt-detail-pay-${debt.id}'),
                    onPressed: () =>
                        unawaited(showDebtMovementSheet(context, debt: debt)),
                    icon: const Icon(Icons.payments_outlined),
                    label: Text(owedToMe ? 'Me pagó' : 'Pagar'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => unawaited(
                      showDebtMovementSheet(
                        context,
                        debt: debt,
                        isPayment: false,
                      ),
                    ),
                    child: Text(owedToMe ? 'Prestar más' : 'Me prestó más'),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 24),
          const _Header('Con quién'),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              key: const Key('debt-detail-person'),
              leading: CircleAvatar(
                child: Text(debt.person.name.characters.first.toUpperCase()),
              ),
              title: Text(debt.person.name),
              subtitle: Text(owedToMe ? 'Te debe' : 'Le debes'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () =>
                  unawaited(context.push(Routes.person(debt.person.id))),
            ),
          ),
          const SizedBox(height: 24),
          const _Header('De dónde salió'),
          const SizedBox(height: 8),
          Card(
            child: ListTile(
              key: const Key('debt-detail-origin'),
              leading: Icon(switch (history.originKind) {
                DebtOriginKind.moved => Icons.account_balance_outlined,
                DebtOriginKind.existing => Icons.history,
                DebtOriginKind.shared => Icons.groups_outlined,
                DebtOriginKind.unknown => Icons.help_outline,
              }),
              title: Text(
                debtOriginLabel(debt, history, today) ??
                    'No queda el movimiento con el que empezó.',
              ),
              subtitle: history.accounts.length > 1
                  ? Text('Cuentas usadas: ${history.accounts.join(', ')}')
                  : null,
            ),
          ),
          if (history.events.isNotEmpty) ...[
            const SizedBox(height: 24),
            const _Header('Historial'),
            const SizedBox(height: 8),
            Card(
              key: const Key('debt-detail-history'),
              child: Column(
                children: withDividers([
                  for (final e in history.events.reversed)
                    _EventTile(
                      event: e,
                      owedToMe: owedToMe,
                      today: today,
                      onTap: switch (e.transactionId) {
                        final id? => switch (txs
                            .where((t) => t.id == id)
                            .firstOrNull) {
                          final tx? => () => unawaited(
                            showTransactionEditor(context, existing: tx),
                          ),
                          null => null,
                        },
                        null => null,
                      },
                    ),
                ], indent: RowDivider.avatarIndent),
              ),
            ),
          ],
          if (debt.person.note case final note?) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(note, style: text.bodySmall),
            ),
          ],
        ],
      ),
    );
  }
}

/// Lo que falta, el total, lo pagado y el vencimiento, sobre el color del
/// inicio.
class _Hero extends StatelessWidget {
  const _Hero({required this.debt, required this.today});

  final Debt debt;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceColors.of(context);
    final on = colors.onHero;
    final text = Theme.of(context).textTheme
        .apply(bodyColor: on, displayColor: on);
    final soft = on.withValues(alpha: 0.8);
    final total = debt.total;
    final progress = total.isZero ? 1.0 : debt.paid.minor / total.minor;
    final due = debt.dueDate;
    final overdue = debt.isOverdue(today);
    return DecoratedBox(
      key: const Key('debt-detail-hero'),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.sheet),
        gradient: LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [colors.heroStart, colors.heroMid, colors.heroEnd],
          stops: const [0, 0.7, 1],
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${debt.direction.label} · ${debt.person.name}',
              style: text.titleSmall?.copyWith(color: soft),
            ),
            const SizedBox(height: 8),
            Text(
              debt.isSettled ? 'Saldada' : 'Falta',
              style: text.labelLarge?.copyWith(color: soft),
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(
                debt.pending,
                key: const Key('debt-detail-pending'),
                style: text.displaySmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(AppRadii.pill),
              child: LinearProgressIndicator(
                value: progress.clamp(0, 1),
                minHeight: 8,
                color: on,
                backgroundColor: on.withValues(alpha: 0.25),
                semanticsLabel:
                    'Pagado ${MoneyFormatter.format(debt.paid)} de '
                    '${MoneyFormatter.format(total)}',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Pagado ${MoneyFormatter.format(debt.paid)} de '
              '${MoneyFormatter.format(total)}',
              key: const Key('debt-detail-paid'),
              style: text.bodyMedium,
            ),
            if (due != null && !debt.isSettled)
              Text(
                '${overdue ? 'Venció' : 'Vence'} '
                '${DateLabels.short(due, today: today)}',
                style: text.bodyMedium?.copyWith(
                  fontWeight: overdue ? FontWeight.w700 : null,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({
    required this.event,
    required this.owedToMe,
    required this.today,
    this.onTap,
  });

  final DebtEvent event;
  final bool owedToMe;
  final LocalDate today;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final e = event;
    final isPayment = e.kind == DebtEventKind.payment;
    final title = switch (e.kind) {
      DebtEventKind.existing => 'Deuda que ya existía',
      DebtEventKind.lent => owedToMe ? 'Le prestaste' : 'Te prestó',
      DebtEventKind.lentMore => owedToMe ? 'Le prestaste más' : 'Te prestó más',
      DebtEventKind.payment => owedToMe ? 'Te pagó' : 'Le pagaste',
      DebtEventKind.shared => 'Gasto compartido: ${e.concept}',
      DebtEventKind.other => e.concept ?? 'Movimiento',
    };
    // El dinero sale de tu cuenta cuando prestas o pagas, y entra cuando te
    // prestan o te pagan.
    final leaves = owedToMe != isPayment;
    final where = switch (e.accountName) {
      final name? =>
        '${leaves ? 'salió de' : 'entró a'} $name'
            '${e.accountAmount == null ? '' : ' (${MoneyFormatter.format(e.accountAmount!)})'}',
      null => null,
    };
    final scheme = Theme.of(context).colorScheme;
    return ListTile(
      key: Key('debt-event-${e.transactionId ?? 'inicio'}'),
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: Icon(switch (e.kind) {
          DebtEventKind.payment => Icons.payments_outlined,
          DebtEventKind.shared => Icons.groups_outlined,
          DebtEventKind.existing => Icons.history,
          _ => Icons.swap_horiz,
        }),
      ),
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [DateLabels.short(e.date, today: today), ?where].join(' · '),
      ),
      trailing: MoneyText(isPayment ? -e.amount : e.amount),
      onTap: onTap,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

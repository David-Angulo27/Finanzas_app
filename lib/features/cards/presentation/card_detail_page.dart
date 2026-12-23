import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/sharing/share_summary.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/large_text.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../reconciliation/presentation/reconcile_sheet.dart';
import '../../recurring/presentation/calendar_event_sheet.dart';
import '../../sharing/presentation/share_preview_page.dart';
import '../../transactions/presentation/transaction_editor.dart';
import '../../transactions/presentation/transaction_tile.dart';
import 'card_editor.dart';
import 'card_payment_sheet.dart';
import 'cash_advance_sheet.dart';
import 'legacy_plan_sheet.dart';
import 'plan_terms_sheet.dart';

/// Detalle de una tarjeta: deuda, cupo, próximo pago, compras a cuotas y
/// movimientos.
class CardDetailPage extends ConsumerWidget {
  const CardDetailPage({required this.cardId, super.key});

  final String cardId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cards = ref.watch(cardsProvider);
    final card = cards.value?.where((c) => c.account.id == cardId).firstOrNull;
    if (card == null) {
      return Scaffold(
        appBar: const GlassAppBar(),
        body: Center(
          child: cards.isLoading
              ? const CircularProgressIndicator()
              : const Text('La tarjeta no existe.'),
        ),
      );
    }

    final today = ref.today;
    final all = ref.watch(installmentPlansProvider(cardId)).value ?? const [];
    // Los avances van en su propia sección (D100).
    final plans = all.where((p) => !p.isAdvance).toList();
    final advances = all.where((p) => p.isAdvance).toList();
    final active = plans.where((p) => !p.isCompleted).toList();
    final completed = plans.where((p) => p.isCompleted).toList();
    final activeAdvances = advances.where((p) => !p.isCompleted).toList();
    final paidAdvances = advances.where((p) => p.isCompleted).toList();
    final movements = (ref.watch(transactionsProvider).value ?? const [])
        .where((t) => t.lines.any((l) => l.accountId == cardId))
        .take(20)
        .toList();
    final archived = card.account.isArchived;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: Text(
          DebitCard.labelFor(card.account.name, card.account.lastDigits),
        ),
        actions: [
          if (!archived)
            IconButton(
              tooltip: 'Conciliar con el extracto',
              icon: const Icon(Icons.fact_check_outlined),
              onPressed: () =>
                  unawaited(showReconcileSheet(context, card.account)),
            ),
          IconButton(
            tooltip: 'Editar tarjeta',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => unawaited(showCardEditor(context, existing: card)),
          ),
        ],
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          _Summary(card: card, today: today),
          const SizedBox(height: 12),
          if (!archived)
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () =>
                        unawaited(showCardPaymentSheet(context, card)),
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Pagar'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => unawaited(
                      showTransactionEditor(context, initialAccountId: cardId),
                    ),
                    icon: const Icon(Icons.shopping_bag_outlined),
                    label: const Text('Compra'),
                  ),
                ),
              ],
            )
          else
            const Card(
              child: ListTile(
                leading: Icon(Icons.archive_outlined),
                title: Text('Tarjeta archivada'),
                subtitle: Text(
                  'Reactívala desde "Editar" para volver a usarla.',
                ),
              ),
            ),
          // El día de pago de cada mes en el calendario del teléfono (D98).
          if (!archived &&
              (ref.watch(calendarAvailableProvider).value ?? false)) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('card-calendar'),
              onPressed: () =>
                  unawaited(showCardCalendarSheet(context, card, today)),
              icon: const Icon(Icons.event_available_outlined),
              label: const Text('Agregar el día de pago al calendario'),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              const Expanded(child: _Header('Compras a cuotas')),
              if (!card.account.isArchived)
                TextButton.icon(
                  key: const Key('add-legacy-plan'),
                  onPressed: () =>
                      unawaited(showLegacyPlanSheet(context, card)),
                  icon: const Icon(Icons.history),
                  label: const Text('Anterior a la app'),
                ),
            ],
          ),
          if (active.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(
                'No hay cuotas pendientes. Al registrar una compra con esta '
                'tarjeta puedes diferirla a cuotas.',
              ),
            )
          else
            Card(
              child: Column(
                children: withDividers([
                  for (final p in active) _PlanTile(plan: p, today: today),
                ], indent: 16),
              ),
            ),
          if (completed.isNotEmpty) ...[
            const SizedBox(height: 8),
            Card(
              child: ExpansionTile(
                title: Text('Compras ya pagadas (${completed.length})'),
                shape: const Border(),
                children: [
                  for (final p in completed) _PlanTile(plan: p, today: today),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          Row(
            children: [
              const Expanded(child: _Header('Avances')),
              if (!archived)
                TextButton.icon(
                  key: const Key('add-advance'),
                  onPressed: () =>
                      unawaited(showCashAdvanceSheet(context, card: card)),
                  icon: const Icon(Icons.add),
                  label: const Text('Registrar avance'),
                ),
            ],
          ),
          if (activeAdvances.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text(
                'Sin avances pendientes. Un avance es dinero que te presta el '
                'banco con la tarjeta: llega a tu cuenta y se paga a cuotas.',
              ),
            )
          else
            Card(
              key: const Key('card-advances'),
              child: Column(
                children: withDividers([
                  for (final p in activeAdvances)
                    _PlanTile(plan: p, today: today),
                ], indent: 16),
              ),
            ),
          if (paidAdvances.isNotEmpty) ...[
            const SizedBox(height: 8),
            Card(
              child: ExpansionTile(
                title: Text('Avances ya pagados (${paidAdvances.length})'),
                shape: const Border(),
                children: [
                  for (final p in paidAdvances)
                    _PlanTile(plan: p, today: today),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          const _Header('Movimientos de la tarjeta'),
          if (movements.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text('Aún no hay movimientos en esta tarjeta.'),
            )
          else
            Card(
              child: Column(
                children: withDividers([
                  for (final tx in movements)
                    TransactionTile(
                      tx: tx,
                      onTap: () => unawaited(
                        showTransactionEditor(context, existing: tx),
                      ),
                    ),
                ], indent: RowDivider.avatarIndent),
              ),
            ),
        ],
      ),
    );
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.card, required this.today});

  final CardSummary card;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final limit = card.details.creditLimit;
    final used = limit.isZero
        ? 0.0
        : (card.debt.minor / limit.minor).clamp(0.0, 1.0);
    final fee = card.details.fee;
    final suggested = card.suggestedPayment(today);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Deuda', style: theme.textTheme.labelLarge),
            MoneyText(
              card.debt,
              tone: card.debt.isZero ? MoneyTone.neutral : MoneyTone.debt,
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            if (card.creditBalance.isPositive)
              Text(
                'Saldo a favor: ${MoneyFormatter.format(card.creditBalance)}',
                style: theme.textTheme.bodyMedium,
              ),
            const SizedBox(height: 16),
            Semantics(
              label: 'Cupo usado ${(used * 100).round()} por ciento',
              child: LinearProgressIndicator(
                value: used,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                color: card.isOverLimit ? theme.colorScheme.error : colors.debt,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _Figure(
                    label: 'Cupo disponible',
                    money: card.availableCredit,
                  ),
                ),
                Expanded(
                  child: _Figure(label: 'Cupo total', money: limit),
                ),
              ],
            ),
            if (card.isOverLimit) ...[
              const SizedBox(height: 8),
              Text(
                'Superaste el cupo de la tarjeta.',
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ],
            const Divider(height: 32),
            Row(
              children: [
                Expanded(
                  child: _Figure(
                    label:
                        'Pago sugerido al '
                        '${DateLabels.short(card.nextDue(today), today: today)}',
                    money: suggested,
                  ),
                ),
                IconButton(
                  tooltip: '¿Cómo se calcula?',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => unawaited(
                    showInfoDialog(
                      context,
                      title: 'Pago sugerido',
                      message:
                          'Es toda la deuda menos las cuotas que vencen después '
                          'del próximo pago. Incluye las compras a una cuota, '
                          'los cargos y las cuotas de este mes.\n\n'
                          'Los intereses de las compras a cuotas se estiman '
                          'con la tasa que pusiste en cada una.\n\n'
                          'Es una estimación: el valor exacto lo indica el '
                          'extracto de tu banco.',
                    ),
                  ),
                ),
              ],
            ),
            if (card.interestDue(today) case final interest
                when interest.isPositive)
              Text(
                'Más unos ${MoneyFormatter.format(interest)} de intereses.',
                style: theme.textTheme.bodyMedium,
              ),
            const SizedBox(height: 8),
            Text(
              'Corte el día ${card.details.statementDay} · pago el día '
              '${card.details.dueDay}',
              style: theme.textTheme.bodySmall,
            ),
            if (fee != null)
              Text(
                'Cuota de manejo ${MoneyFormatter.format(fee.amount)} '
                '${fee.frequency.label.toLowerCase()} · próximo cobro '
                '${DateLabels.short(fee.nextChargeDate, today: today)}',
                style: theme.textTheme.bodySmall,
              ),
          ],
        ),
      ),
    );
  }
}

class _PlanTile extends ConsumerWidget {
  const _PlanTile({required this.plan, required this.today});

  final InstallmentPlanView plan;
  final LocalDate today;

  /// "Tasa cero" o "1,85 % mensual desde la cuota 4 · faltan unos $37.000".
  static String _termsLabel(InstallmentPlanView plan) {
    final rate = plan.terms.rate;
    if (rate == null) return 'Tasa cero';
    final pending = plan.pendingInterest;
    return [
      plan.terms.fromNumber == 1
          ? rate.label
          : '${rate.label} desde la cuota ${plan.terms.fromNumber}',
      if (pending.isPositive)
        'faltan unos ${MoneyFormatter.format(pending)} de intereses',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final next = plan.nextPending;
    final slots = amountSlots(
      context,
      subtitle: Text(
        [
          '${plan.paidCount}/${plan.count} cuotas',
          if (next != null)
            'próxima ${DateLabels.short(next.dueDate, today: today)}',
        ].join(' · '),
      ),
      amount: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: context.largeText
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          MoneyText(plan.pendingPrincipal, style: theme.textTheme.titleSmall),
          Text(
            plan.isLegacy
                ? 'de ${MoneyFormatter.format(plan.total)} al empezar'
                : 'de ${MoneyFormatter.format(plan.total)}',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
    final calendar =
        plan.isAdvance &&
        !plan.isCompleted &&
        (ref.watch(calendarAvailableProvider).value ?? false);
    return ExpansionTile(
      key: Key('plan-${plan.id}'),
      shape: const Border(),
      leading: EmojiAvatar(plan.isAdvance ? '🏦' : plan.categoryEmoji ?? '🛍️'),
      title: Text(plan.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
      childrenPadding: const EdgeInsets.only(bottom: 8),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: LinearProgressIndicator(
            value: plan.count == 0 ? 0 : plan.paidCount / plan.count,
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            plan.isLegacy
                ? 'Compra anterior a la app: su deuda ya está en la deuda '
                      'inicial de la tarjeta. ${plan.priorPaidCount} cuotas '
                      'pagadas antes de empezar.'
                : plan.isAdvance
                ? [
                    'Avance del ${DateLabels.numeric(plan.purchaseDate)}'
                        '${plan.toAccountName == null ? '' : ' a ${plan.toAccountName}'}.',
                    if (plan.advanceFee case final fee?)
                      'Comisión: ${MoneyFormatter.format(fee)}.',
                    'Los intereses se registran aparte, al pagar la tarjeta.',
                  ].join(' ')
                : 'Compra del ${DateLabels.numeric(plan.purchaseDate)}. Los '
                      'intereses se registran aparte, al pagar la tarjeta.',
            style: theme.textTheme.bodySmall,
          ),
        ),
        ListTile(
          key: Key('plan-terms-${plan.id}'),
          dense: true,
          leading: const Icon(Icons.percent_outlined),
          title: Text(_termsLabel(plan)),
          subtitle: plan.terms.note == null ? null : Text(plan.terms.note!),
          trailing: const Icon(Icons.edit_outlined, size: 20),
          onTap: () => unawaited(showPlanTermsSheet(context, plan)),
        ),
        if (plan.isAdvance && plan.transactionId != null)
          ListTile(
            key: Key('plan-edit-${plan.id}'),
            dense: true,
            leading: const Icon(Icons.edit_note_outlined),
            title: const Text('Editar o eliminar el avance'),
            onTap: () => unawaited(() async {
              final tx = (ref.read(transactionsProvider).value ?? const [])
                  .where((t) => t.id == plan.transactionId)
                  .firstOrNull;
              if (tx != null) await showCashAdvanceSheet(context, existing: tx);
            }()),
          ),
        // Las cuotas del avance en el calendario del teléfono (D98, D100).
        if (calendar)
          ListTile(
            key: Key('plan-calendar-${plan.id}'),
            dense: true,
            leading: const Icon(Icons.event_available_outlined),
            title: const Text('Agregar al calendario'),
            onTap: () => unawaited(showPlanCalendarSheet(context, plan)),
          ),
        // Compartir es solo para compras a cuotas (D88).
        if (!plan.isAdvance)
          ListTile(
            key: Key('plan-share-${plan.id}'),
            dense: true,
            leading: const Icon(Icons.share_outlined),
            title: const Text('Compartir'),
            onTap: () => unawaited(
              showSharePreview(
                context,
                ShareRules.ofPlan(plan),
                transactionId: plan.transactionId,
              ),
            ),
          ),
        if (plan.isLegacy)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: TextButton.icon(
                onPressed: () => unawaited(() async {
                  final ok = await confirmAction(
                    context,
                    title: 'Quitar estas cuotas',
                    message:
                        'Se quita el calendario de "${plan.title}". La deuda '
                        'de la tarjeta no cambia.',
                    confirmLabel: 'Quitar',
                    destructive: true,
                  );
                  if (!ok) return;
                  try {
                    await ref
                        .read(cardRepositoryProvider)
                        .deleteLegacyPlan(plan.id);
                  } on Object catch (e) {
                    if (context.mounted) showErrorSnack(context, e);
                  }
                }()),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Quitar estas cuotas'),
              ),
            ),
          ),
        for (final i in plan.installments)
          _InstallmentRow(installment: i, count: plan.count, today: today),
      ],
    );
  }
}

class _InstallmentRow extends ConsumerWidget {
  const _InstallmentRow({
    required this.installment,
    required this.count,
    required this.today,
  });

  final InstallmentView installment;
  final int count;
  final LocalDate today;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final i = installment;
    // Pagada por un pago registrado: se desmarca eliminando ese pago.
    final paidByPayment = i.isPaid && i.paidManuallyOn == null;
    final overdue = !i.isPaid && i.dueDate.isBefore(today);
    return CheckboxListTile(
      dense: true,
      value: i.isPaid,
      title: Text('Cuota ${i.number} de $count'),
      subtitle: Text(
        [
          if (paidByPayment)
            'Pagada con un pago registrado'
          else if (i.isPaid)
            'Marcada como pagada'
          else if (overdue)
            'Venció el ${DateLabels.numeric(i.dueDate)}'
          else
            'Vence ${DateLabels.short(i.dueDate, today: today)}',
          if (!i.isPaid)
            if (i.pendingInterest case final interest?)
              '+ ${MoneyFormatter.format(interest)} de interés',
        ].join(' · '),
        style: overdue
            ? TextStyle(color: Theme.of(context).colorScheme.error)
            : null,
      ),
      secondary: MoneyText(i.principal),
      onChanged: paidByPayment
          ? null
          : (v) => unawaited(() async {
              try {
                await ref
                    .read(cardRepositoryProvider)
                    .setInstallmentPaidManually(
                      i.id,
                      paidOn: (v ?? false) ? today : null,
                    );
              } on Object catch (e) {
                if (context.mounted) showErrorSnack(context, e);
              }
            }()),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({required this.label, required this.money});

  final String label;
  final Money money;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelMedium),
      MoneyText(money, style: Theme.of(context).textTheme.titleLarge),
    ],
  );
}

class _Header extends StatelessWidget {
  const _Header(this.title);

  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 8),
    child: Text(title, style: AppTypography.sectionTitle(context)),
  );
}

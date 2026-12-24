import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/errors.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan.dart';
import '../../../domain/rates/conversion.dart';
import '../../../domain/recurring/calendar_event.dart';
import '../../../domain/recurring/recurring.dart';
import '../../../domain/recurring/recurring_totals.dart';
import '../../../shared/emojis/hoymoni_emoji.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/entity_avatar.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/large_text.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../capture/presentation/recurring_aliases_field.dart';
import '../../categories/presentation/categories_page.dart';
import '../../loans/presentation/loan_payment_sheet.dart';
import '../../permissions/permission_flow.dart';
import '../../rates/presentation/currency_fields.dart';
import 'calendar_event_sheet.dart';

/// Movimientos recurrentes: pendientes por confirmar y reglas.
class RecurringPage extends ConsumerWidget {
  const RecurringPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final rules = ref.watch(recurringRulesProvider).value ?? const [];
    final cards = ref.watch(cardsProvider).value ?? const [];
    final fees = RecurringTotalsRules.cardFees(cards);
    final plans = RecurringTotalsRules.pendingPlans(
      ref.watch(allInstallmentPlansProvider).value ?? const [],
      cards,
    );
    final loans = LoanRules.active(ref.watch(loansProvider).value ?? const []);
    final totals = RecurringTotalsRules.monthly(
      rules: rules,
      cards: cards,
      plans: plans,
      loans: loans,
    );
    final payers = RecurringTotalsRules.byPayer(
      rules: rules,
      cards: cards,
      plans: plans,
    );
    final dueLoans = ref.watch(dueLoansProvider);
    final pending = ref.watch(pendingOccurrencesProvider);
    final today = ref.today;
    final savings = [
      for (final r in rules)
        if (r.isSavings) r,
    ];
    final others = [
      for (final r in rules)
        if (!r.isSavings) r,
    ];

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Recurrentes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(showRecurringEditor(context)),
        icon: const Icon(Icons.add),
        label: const Text('Nuevo recurrente'),
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 96)),
        children: [
          if (totals.isNotEmpty) ...[
            _TotalsCard(totals: totals),
            const SizedBox(height: 24),
          ],
          if (pending.isNotEmpty || dueLoans.isNotEmpty) ...[
            Text('Por confirmar', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            PendingOccurrencesCard(pending: pending, loans: dueLoans),
            const SizedBox(height: 24),
          ],
          Text('Reglas', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          if (others.isEmpty)
            const Padding(
              padding: EdgeInsets.all(8),
              child: Text(
                'Programa lo que se repite: arriendo, salario o '
                'suscripciones. Te recordará confirmarlo con el importe real, '
                'o lo registrará solo si lo marcas como automático.',
              ),
            )
          else
            Card(
              child: Column(
                children: withDividers([
                  for (final r in others) _RuleTile(rule: r, today: today),
                ], indent: RowDivider.avatarIndent),
              ),
            ),
          // Debajo de las reglas, para no mover lo de arriba (D104).
          if (payers.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Por cuenta y tarjeta', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            _PayersCard(
              payers: payers,
              creditCards: {for (final c in cards) c.account.id},
            ),
          ],
          const SizedBox(height: 24),
          Text('Aportes a ahorros', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          _ExplainedCard(
            explanation:
                'Aparta una cantidad fija cada semana, quincena o mes, sin '
                'metas ni montos finales. Nada se descuenta solo: cada aporte '
                'te espera en "Por confirmar".',
            children: [
              for (final r in savings) _SavingsTile(rule: r, today: today),
              ListTile(
                key: const Key('new-savings'),
                leading: EmojiAvatar.drawing(HoymoniEmoji.ahorro),
                title: const Text('Nuevo aporte a ahorros'),
                trailing: const Icon(Icons.add),
                onTap: () => unawaited(showSavingsEditor(context)),
              ),
            ],
          ),
          if (loans.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Préstamos', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            _ExplainedCard(
              explanation:
                  'Es la próxima cuota de cada préstamo; cuando vence, sale '
                  'arriba, en "Por confirmar". Toca uno para marcarlo como '
                  'esencial o flexible.',
              children: [
                for (final l in loans) _LoanTile(loan: l, today: today),
              ],
            ),
          ],
          if (plans.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text('Compras a cuotas', style: theme.textTheme.titleMedium),
            const SizedBox(height: 8),
            _ExplainedCard(
              explanation:
                  'Salen solas de tus compras con tarjeta y se quitan al '
                  'terminar de pagarlas. Toca una para marcarla como esencial '
                  'o flexible.',
              children: [
                for (final p in plans) _PlanTile(plan: p, today: today),
              ],
            ),
          ],
          if (fees.isNotEmpty) ...[
            const SizedBox(height: 24),
            Text(
              'Cuotas de manejo de tarjetas',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            _ExplainedCard(
              explanation:
                  'Se cobran solas en cada tarjeta y cuentan como esenciales. '
                  'Se cambian desde la tarjeta.',
              children: [
                for (final f in fees) _CardFeeTile(fee: f, today: today),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Lista con su explicación en la parte de abajo.
class _ExplainedCard extends StatelessWidget {
  const _ExplainedCard({required this.explanation, required this.children});

  final String explanation;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...withDividers(children, indent: RowDivider.avatarIndent),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
          child: Text(
            explanation,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );
}

/// Cuánto se le cobra al mes a cada cuenta y tarjeta (D104).
class _PayersCard extends StatelessWidget {
  const _PayersCard({required this.payers, required this.creditCards});

  final List<RecurringPayer> payers;

  /// Ids de las tarjetas de crédito, para su ícono.
  final Set<String> creditCards;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _ExplainedCard(
      explanation:
          'Al mes, lo que se cobra en cada una: gastos recurrentes, cuotas '
          'de manejo y cuotas de compras. Lo de una tarjeta débito sale de '
          'su cuenta; lo de una tarjeta de crédito sube su deuda. Los '
          'préstamos no entran: cada cuota se paga desde la cuenta que '
          'elijas.',
      children: [
        for (final p in payers)
          ListTile(
            key: Key('payer-${p.debitCardId ?? p.accountId}'),
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.secondaryContainer,
              foregroundColor: theme.colorScheme.onSecondaryContainer,
              child: Icon(
                p.debitCardId != null
                    ? Icons.payment_outlined
                    : creditCards.contains(p.accountId)
                    ? Icons.credit_card
                    : Icons.account_balance_outlined,
              ),
            ),
            title: Text(p.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [
                if (p.debitCardId != null)
                  'Débito'
                else if (creditCards.contains(p.accountId))
                  'Crédito',
                p.count == 1 ? '1 compromiso' : '${p.count} compromisos',
              ].join(' · '),
            ),
            trailing: MoneyText(p.monthly, style: theme.textTheme.titleSmall),
          ),
      ],
    );
  }
}

/// Lo que hay que tener listo cada mes, con su explicación abajo.
class _TotalsCard extends StatelessWidget {
  const _TotalsCard({required this.totals});

  final List<RecurringTotals> totals;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget row(String label, Money amount, {bool strong = false}) {
      final style = strong
          ? theme.textTheme.titleMedium
          : theme.textTheme.bodyLarge;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(label, style: style)),
            const SizedBox(width: 12),
            MoneyText(amount, style: style),
          ],
        ),
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Compromisos al mes', style: theme.textTheme.titleMedium),
            for (final t in totals) ...[
              const SizedBox(height: 8),
              if (totals.length > 1)
                Text(t.currencyCode, style: theme.textTheme.labelLarge),
              row('Total recurrentes esenciales', t.essential),
              row('Total recurrentes flexibles', t.flexible),
              const Divider(),
              row('Total de recurrentes', t.total, strong: true),
            ],
            const SizedBox(height: 8),
            Text(
              [
                'Esenciales: lo que debes pagar sí o sí. Flexibles: lo que '
                    'puedes reducir o quitar.',
                'Solo cuenta lo activo. Lo semanal, trimestral o anual se '
                    'pasa a lo que equivale en un mes.',
                for (final t in totals)
                  if (t.installments.isPositive)
                    'Incluye ${MoneyFormatter.format(t.installments)} de '
                        'cuotas de tarjeta: debes tenerlos listos, pero la '
                        'compra ya se contó como gasto.',
                for (final t in totals)
                  if (t.loans.isPositive)
                    'Incluye ${MoneyFormatter.format(t.loans)} de cuotas de '
                        'préstamos: de ellas, solo los intereses y el seguro '
                        'son gasto.',
              ].join('\n\n'),
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

/// Próxima cuota de una compra con tarjeta. Se paga desde la tarjeta; aquí se
/// marca como esencial o flexible.
class _PlanTile extends StatelessWidget {
  const _PlanTile({required this.plan, required this.today});

  final InstallmentPlanView plan;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final next = plan.nextPending!;
    final date = DateLabels.short(next.dueDate, today: today);
    final slots = amountSlots(
      context,
      amount: MoneyText(plan.nextAmount),
      subtitle: Text(
        [
          if (plan.isAdvance) 'Avance',
          plan.cardName,
          'cuota ${next.number} de ${plan.count}',
          next.dueDate.isBefore(today) ? 'venció: $date' : 'vence: $date',
          if (next.pendingInterest != null) 'con interés estimado',
          plan.priority.label,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    return ListTile(
      key: Key('recurring-plan-${plan.id}'),
      leading: EmojiAvatar(plan.isAdvance ? '🏦' : plan.categoryEmoji ?? '🛍️'),
      title: Text(plan.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
      onTap: () => unawaited(
        _showCommitment(
          context,
          title: plan.title,
          detail: [
            'Cuota ${next.number} de ${plan.count}: '
                '${MoneyFormatter.format(plan.nextAmount)}',
            if (next.pendingInterest case final interest?)
              'incluye unos ${MoneyFormatter.format(interest)} de interés',
            'faltan ${MoneyFormatter.format(plan.pendingPrincipal)} en total',
          ].join(' · '),
          priority: plan.priority,
          onPriority: (ref, p) =>
              ref.read(cardRepositoryProvider).updatePlanPriority(plan.id, p),
          action: 'Ver en la tarjeta',
          actionIcon: Icons.credit_card,
          route: Routes.card(plan.cardId),
          // Las cuotas de un avance, en el calendario (D98, D100).
          onCalendar: plan.isAdvance
              ? (context) => showPlanCalendarSheet(context, plan)
              : null,
        ),
      ),
    );
  }
}

/// Próxima cuota de un préstamo. Se paga desde el préstamo o desde "Por
/// confirmar"; aquí se marca como esencial o flexible.
class _LoanTile extends StatelessWidget {
  const _LoanTile({required this.loan, required this.today});

  final Loan loan;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final next = loan.next!;
    final date = DateLabels.short(next.dueDate, today: today);
    final number = next.number <= loan.installmentCount
        ? 'Cuota ${next.number} de ${loan.installmentCount}'
        : 'Lo que falta';
    final slots = amountSlots(
      context,
      amount: MoneyText(next.total),
      subtitle: Text(
        [
          number,
          next.dueDate.isBefore(today) ? 'venció: $date' : 'vence: $date',
          loan.priority.label,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    return ListTile(
      key: Key('recurring-loan-${loan.id}'),
      leading: EntityAvatar.of(loan.account),
      title: Text(loan.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
      onTap: () => unawaited(
        _showCommitment(
          context,
          title: loan.name,
          detail: [
            '$number: ${MoneyFormatter.format(next.total)}',
            if (next.cost.isPositive)
              '${MoneyFormatter.format(next.cost)} son gasto y el resto baja '
                  'tu deuda',
            'debes ${MoneyFormatter.format(loan.pending)} en total',
          ].join(' · '),
          priority: loan.priority,
          onPriority: (ref, p) =>
              ref.read(loanRepositoryProvider).updatePriority(loan.id, p),
          action: 'Ver el préstamo',
          actionIcon: Icons.account_balance_outlined,
          route: Routes.loan(loan.id),
        ),
      ),
    );
  }
}

/// Esencial o flexible, y el camino a la tarjeta o al préstamo.
Future<void> _showCommitment(
  BuildContext page, {
  required String title,
  required String detail,
  required RecurringPriority priority,
  required Future<void> Function(WidgetRef ref, RecurringPriority priority)
  onPriority,
  required String action,
  required IconData actionIcon,
  required String route,
  Future<void> Function(BuildContext context)? onCalendar,
}) => showSoftSheet<void>(
  context: page,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (sheet) => _CommitmentSheet(
    title: title,
    detail: detail,
    priority: priority,
    onPriority: onPriority,
    onCalendar: onCalendar,
    action: OutlinedButton.icon(
      onPressed: () {
        Navigator.of(sheet).pop();
        if (page.mounted) unawaited(page.push(route));
      },
      icon: Icon(actionIcon),
      label: Text(action),
    ),
  ),
);

class _CommitmentSheet extends ConsumerStatefulWidget {
  const _CommitmentSheet({
    required this.title,
    required this.detail,
    required this.priority,
    required this.onPriority,
    required this.action,
    this.onCalendar,
  });

  final String title;
  final String detail;
  final RecurringPriority priority;
  final Future<void> Function(WidgetRef ref, RecurringPriority priority)
  onPriority;
  final Widget action;
  final Future<void> Function(BuildContext context)? onCalendar;

  @override
  ConsumerState<_CommitmentSheet> createState() => _CommitmentSheetState();
}

class _CommitmentSheetState extends ConsumerState<_CommitmentSheet> {
  late RecurringPriority _priority = widget.priority;
  String? _error;

  Future<void> _setPriority(RecurringPriority priority) async {
    final previous = _priority;
    setState(() {
      _priority = priority;
      _error = null;
    });
    try {
      await widget.onPriority(ref, priority);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _priority = previous;
        _error = errorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SheetForm(
      error: _error,
      footer: widget.action,
      children: [
        Text(widget.title, style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(widget.detail, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 16),
        _PriorityField(
          value: _priority,
          onChanged: (p) => unawaited(_setPriority(p)),
        ),
        if (widget.onCalendar case final onCalendar?
            when ref.watch(calendarAvailableProvider).value ?? false) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            key: const Key('commitment-calendar'),
            onPressed: () => unawaited(onCalendar(context)),
            icon: const Icon(Icons.event_available_outlined),
            label: const Text('Agregar al calendario'),
          ),
        ],
      ],
    );
  }
}

/// Esencial o flexible, con lo que significa cada uno.
class _PriorityField extends StatelessWidget {
  const _PriorityField({required this.value, required this.onChanged});

  final RecurringPriority value;
  final ValueChanged<RecurringPriority> onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Tipo de gasto', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<RecurringPriority>(
          key: const Key('recurring-priority'),
          segments: [
            for (final p in RecurringPriority.values)
              ButtonSegment(value: p, label: Text(p.label)),
          ],
          selected: {value},
          showSelectedIcon: false,
          onSelectionChanged: (s) => onChanged(s.first),
        ),
        const SizedBox(height: 4),
        Text(switch (value) {
          RecurringPriority.essential => 'Lo debes pagar sí o sí.',
          RecurringPriority.flexible =>
            'Lo puedes reducir o quitar si hace falta.',
        }, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// Cuota de manejo de una tarjeta. Solo se muestra: la tarjeta la cobra y
/// se configura allí.
class _CardFeeTile extends StatelessWidget {
  const _CardFeeTile({required this.fee, required this.today});

  final CardFeeCommitment fee;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final f = fee.fee;
    final slots = amountSlots(
      context,
      amount: MoneyText(-f.amount, tone: MoneyTone.signed),
      subtitle: Text(
        [
          f.frequency.label,
          'Próximo ${DateLabels.short(f.nextChargeDate, today: today)}',
          fee.priority.label,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    return ListTile(
      leading: EmojiAvatar.drawing(HoymoniEmoji.cuotaManejo),
      title: Text(
        'Cuota de manejo · ${fee.cardName}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
      onTap: () => unawaited(context.push(Routes.card(fee.cardId))),
    );
  }
}

/// Un aporte fijo a ahorros (D101): de dónde sale, a dónde llega y cuándo.
class _SavingsTile extends StatelessWidget {
  const _SavingsTile({required this.rule, required this.today});

  final RecurringRule rule;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final r = rule;
    final status = r.isPaused
        ? 'En pausa'
        : r.isFinished
        ? 'Terminado'
        : 'Próximo ${DateLabels.short(r.nextDate, today: today)}';
    final slots = amountSlots(
      context,
      amount: MoneyText(r.amount, tone: MoneyTone.neutral),
      subtitle: Text(
        [
          r.frequency.label,
          status,
          '${r.accountName} → ${r.toAccountName}',
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    final tile = ListTile(
      key: Key('savings-${r.id}'),
      leading: EmojiAvatar.drawing(HoymoniEmoji.ahorro),
      title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
      onTap: () => unawaited(showRecurringEditor(context, existing: r)),
    );
    return r.isActive ? tile : Opacity(opacity: 0.6, child: tile);
  }
}

class _RuleTile extends StatelessWidget {
  const _RuleTile({required this.rule, required this.today});

  final RecurringRule rule;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final r = rule;
    final status = r.isPaused
        ? 'En pausa'
        : r.isFinished
        ? 'Terminó'
        : 'Próximo ${DateLabels.short(r.nextDate, today: today)}';
    final accounts = r.type == TransactionType.transfer
        ? '${r.accountName} → ${r.toAccountName}'
        : r.debitCardLabel ?? r.accountName;
    final slots = amountSlots(
      context,
      amount: MoneyText(
        switch (r.type) {
          TransactionType.expense => -r.amount,
          _ => r.amount,
        },
        tone: r.type == TransactionType.transfer
            ? MoneyTone.neutral
            : MoneyTone.signed,
        showPlus: r.type == TransactionType.income,
      ),
      subtitle: Text(
        [
          r.frequency.label,
          if (r.exchange case final x?) MoneyFormatter.format(x.original),
          status,
          if (r.type == TransactionType.expense) r.priority.label,
          if (r.isAutomatic) 'automático',
          ?accounts,
        ].join(' · '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
    // Una regla en pausa o terminada se ve atenuada pero se puede abrir:
    // desde el editor se reactiva, se edita o se elimina.
    final tile = ListTile(
      leading: r.type == TransactionType.transfer
          ? EmojiAvatar.drawing(HoymoniEmoji.transferencia)
          : EmojiAvatar(r.categoryEmoji ?? '•'),
      title: Text(r.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
      onTap: () => unawaited(showRecurringEditor(context, existing: r)),
    );
    return r.isActive ? tile : Opacity(opacity: 0.6, child: tile);
  }
}

/// Lista de ocurrencias y cuotas de préstamos por confirmar (se usa también en Inicio).
class PendingOccurrencesCard extends ConsumerWidget {
  const PendingOccurrencesCard({
    required this.pending,
    this.loans = const [],
    this.limit,
    super.key,
  });

  final List<PendingOccurrence> pending;

  /// Préstamos con una cuota por pagar.
  final List<Loan> loans;
  final int? limit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final today = ref.today;
    final scheme = Theme.of(context).colorScheme;
    Widget tile({
      required LocalDate date,
      required Widget leading,
      required String title,
      required Money amount,
      required VoidCallback onTap,
    }) => ListTile(
      leading: leading,
      title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        date.isBefore(today)
            ? 'Venció ${DateLabels.short(date, today: today)}'
            : 'Hoy',
        style: date.isBefore(today) ? TextStyle(color: scheme.error) : null,
      ),
      trailing: FilledButton.tonal(
        onPressed: onTap,
        child: Text(MoneyFormatter.format(amount)),
      ),
      onTap: onTap,
    );
    final rows = <(LocalDate, Widget)>[
      for (final p in pending)
        (
          p.date,
          tile(
            date: p.date,
            leading: p.rule.isSavings
                ? EmojiAvatar.drawing(HoymoniEmoji.ahorro)
                : p.rule.type == TransactionType.transfer
                ? EmojiAvatar.drawing(HoymoniEmoji.transferencia)
                : EmojiAvatar(p.rule.categoryEmoji ?? '•'),
            title: p.rule.title,
            amount: p.rule.amount,
            onTap: () => unawaited(showConfirmOccurrence(context, p)),
          ),
        ),
      for (final l in loans)
        if (l.next case final next?)
          (
            next.dueDate,
            tile(
              date: next.dueDate,
              leading: EntityAvatar.of(l.account),
              title: l.name,
              amount: next.total,
              onTap: () => unawaited(showLoanPaymentSheet(context, l)),
            ),
          ),
    ];
    if (loans.isNotEmpty) rows.sort((a, b) => a.$1.compareTo(b.$1));
    final max = limit ?? rows.length;
    return Card(
      child: Column(
        children: withDividers(indent: RowDivider.avatarIndent, [
          for (final (_, row) in rows.take(max)) row,
          if (rows.length > max)
            ListTile(dense: true, title: Text('y ${rows.length - max} más…')),
        ]),
      ),
    );
  }
}

/// Confirma (con el importe y la fecha reales) u omite una ocurrencia.
Future<void> showConfirmOccurrence(
  BuildContext context,
  PendingOccurrence occurrence,
) async {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _ConfirmOccurrenceSheet(occurrence: occurrence),
  );
  if (result != null) messenger.showSnackBar(SnackBar(content: Text(result)));
}

class _ConfirmOccurrenceSheet extends ConsumerStatefulWidget {
  const _ConfirmOccurrenceSheet({required this.occurrence});

  final PendingOccurrence occurrence;

  @override
  ConsumerState<_ConfirmOccurrenceSheet> createState() =>
      _ConfirmOccurrenceSheetState();
}

class _ConfirmOccurrenceSheetState
    extends ConsumerState<_ConfirmOccurrenceSheet> {
  RecurringRule get _rule => widget.occurrence.rule;
  final _amount = TextEditingController();
  final _exchange = ExchangeForm();
  late LocalDate _date = widget.occurrence.date;
  String? _error;
  bool _saving = false;

  /// Moneda de la cuenta de destino, en una transferencia.
  String? get _secondCurrency =>
      (ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
          .where((b) => b.account.id == _rule.toAccountId)
          .firstOrNull
          ?.account
          .currencyCode;

  Conversion get _conversion => Conversion(
    main: _rule.amount.currencyCode,
    other: _secondCurrency,
    chosen: _exchange.currency,
  );

  @override
  void initState() {
    super.initState();
    _exchange.show(
      _amount,
      _rule.amount,
      _rule.exchange,
      second: _secondCurrency,
    );
  }

  @override
  void dispose() {
    _amount.dispose();
    _exchange.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final message = await action();
      if (mounted) Navigator.of(context).pop(message);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  Future<void> _confirm() async {
    final typed = MoneyFormatter.tryParse(
      _amount.text,
      Currencies.byCode(_conversion.currency),
    );
    if (typed == null || !typed.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    await _run(() async {
      final (:amount, :exchange) = _exchange.resolve(_conversion, typed);
      await ref
          .read(recurringRepositoryProvider)
          .confirm(
            _rule.id,
            widget.occurrence.date,
            amount: amount,
            exchange: exchange,
            date: _date,
          );
      return _rule.isSavings
          ? 'Aporte confirmado: ${MoneyFormatter.format(typed)} a '
                '${_rule.toAccountName}'
          : '${_rule.title} registrado: ${MoneyFormatter.format(typed)}';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.today;
    return SheetForm(
      error: _error,
      footer: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: _saving
                  ? null
                  : () => unawaited(
                      _run(() async {
                        await ref
                            .read(recurringRepositoryProvider)
                            .skip(_rule.id, widget.occurrence.date);
                        return _rule.isSavings
                            ? '${_rule.title}: omitido esta vez, sin mover '
                                  'dinero'
                            : '${_rule.title}: omitido esta vez';
                      }),
                    ),
              child: Text(
                _rule.isSavings ? 'Omitir este aporte' : 'Omitir esta vez',
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: FilledButton(
              key: const Key('occurrence-confirm'),
              onPressed: _saving ? null : () => unawaited(_confirm()),
              child: Text(_rule.isSavings ? 'Confirmar aporte' : 'Registrar'),
            ),
          ),
        ],
      ),
      children: [
        Text(_rule.title, style: theme.textTheme.titleLarge),
        Text(
          '${_rule.isSavings ? 'Aporte a ahorros' : _rule.type.label} '
          '${_rule.frequency.label.toLowerCase()} · '
          'previsto para el ${DateLabels.numeric(widget.occurrence.date)}',
          style: theme.textTheme.bodySmall,
        ),
        if (_rule.isSavings) ...[
          const SizedBox(height: 8),
          Text(
            'De ${_rule.accountName} a ${_rule.toAccountName}. Hasta que lo '
            'confirmes, ningún saldo cambia.',
            key: const Key('occurrence-savings-note'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 16),
        CurrencyAmountField(
          key: const Key('occurrence-amount'),
          controller: _amount,
          conversion: _conversion,
          onCurrency: (code) => setState(() => _exchange.currency = code),
          label: 'Importe real',
          helperText: 'Cámbialo si esta vez fue distinto.',
        ),
        ExchangeSection(
          form: _exchange,
          conversion: _conversion,
          amount: _amount,
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 12),
        Align(
          alignment: Alignment.centerLeft,
          child: ActionChip(
            avatar: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text(DateLabels.short(_date, today: today)),
            onPressed: () => unawaited(() async {
              final picked = await showSoftDatePicker(
                context: context,
                initialDate: _date.toDateTime(),
                firstDate: DateTime(2000),
                lastDate: today.addDays(366).toDateTime(),
              );
              if (picked != null) {
                setState(() => _date = LocalDate.fromDateTime(picked));
              }
            }()),
          ),
        ),
      ],
    );
  }
}

/// Un aporte fijo a ahorros nuevo (D101).
Future<void> showSavingsEditor(BuildContext context) =>
    showRecurringEditor(context, savings: true);

Future<void> showRecurringEditor(
  BuildContext context, {
  RecurringRule? existing,
  bool savings = false,
}) async {
  // `true` al guardar; el id de la regla nueva si pidió agregarla al
  // calendario (D98).
  final saved = await showSoftSheet<Object>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _RecurringEditor(
      existing: existing,
      savings: savings || (existing?.isSavings ?? false),
    ),
  );
  if (saved is String && context.mounted) {
    // Ya guardada, con su próxima fecha calculada por el repositorio.
    final rules = await ProviderScope.containerOf(
      context,
      listen: false,
    ).read(recurringRepositoryProvider).watchRules().first;
    final rule = rules.where((r) => r.id == saved).firstOrNull;
    if (rule != null && CalendarEvents.canAdd(rule) && context.mounted) {
      await showCalendarEventSheet(context, rule);
    }
  }
  // Para recordarle cuándo confirmarlo (D72).
  if (saved != null && existing == null && context.mounted) {
    await offerNotifications(context);
  }
}

class _RecurringEditor extends ConsumerStatefulWidget {
  const _RecurringEditor({this.existing, this.savings = false});

  final RecurringRule? existing;

  /// Aporte fijo a ahorros (D101): transferencia, nunca automática.
  final bool savings;

  @override
  ConsumerState<_RecurringEditor> createState() => _RecurringEditorState();
}

class _RecurringEditorState extends ConsumerState<_RecurringEditor> {
  late final RecurringRule? _rule = widget.existing;
  late final bool _savings = widget.savings;
  late TransactionType _type =
      _rule?.type ??
      (_savings ? TransactionType.transfer : TransactionType.expense);
  final _amount = TextEditingController();
  final _exchange = ExchangeForm();
  late final _description = TextEditingController(text: _rule?.description);
  late String? _accountId = _rule?.accountId;

  /// Tarjeta débito de la cuenta con la que se cobra (D104). Nula: la cuenta.
  late String? _debitCardId = _rule?.debitCardId;
  late String? _toAccountId = _rule?.toAccountId;
  late String? _categoryId = _rule?.categoryId;
  late RecurrenceFrequency _frequency =
      _rule?.frequency ?? RecurrenceFrequency.monthly;
  late LocalDate _start = _rule?.startDate ?? ref.today;
  late LocalDate? _end = _rule?.endDate;
  late bool _automatic = _rule?.isAutomatic ?? false;
  late RecurringPriority _priority =
      _rule?.priority ?? RecurringPriority.essential;
  String? _error;
  bool _saving = false;

  bool get _isEditing => _rule != null;

  /// Lo que se hizo con cada fecha del aporte (D101).
  late final Stream<List<RecurringOccurrence>>? _history = switch (_rule) {
    final rule? when _savings =>
      ref.read(recurringRepositoryProvider).watchHistory(rule.id),
    _ => null,
  };

  /// La explicación del aporte cambia con la cantidad escrita.
  void _refresh() => setState(() {});

  @override
  void initState() {
    super.initState();
    if (_savings) _amount.addListener(_refresh);
    if (_rule case final rule?) {
      _exchange.show(
        _amount,
        rule.amount,
        rule.exchange,
        second: _currencyOf(rule.toAccountId),
      );
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _exchange.dispose();
    _description.dispose();
    super.dispose();
  }

  List<Account> _accounts({required bool destination}) {
    final all = ref.read(accountBalancesProvider).value ?? const [];
    return [
      for (final b in all)
        if ((!b.account.isArchived ||
                b.account.id == _accountId ||
                b.account.id == _toAccountId) &&
            (b.account.group == AccountGroup.available ||
                (!destination &&
                    _type == TransactionType.expense &&
                    b.account.kind == AccountKind.creditCard)))
          b.account,
    ];
  }

  /// Tarjetas débito de la cuenta elegida, solo para un gasto (D104). Una
  /// archivada solo si el recurrente ya la tenía.
  List<DebitCard> _cardOptions() {
    if (_type != TransactionType.expense || _accountId == null) return const [];
    return [
      for (final c in ref.read(debitCardsProvider).value ?? const <DebitCard>[])
        if (c.accountId == _accountId &&
            (!c.isArchived || c.id == _rule?.debitCardId))
          c,
    ];
  }

  /// Tarjeta a guardar: solo si sigue siendo de la cuenta elegida.
  String? get _validDebitCardId =>
      _cardOptions().any((c) => c.id == _debitCardId) ? _debitCardId : null;

  String? _nameOf(String? accountId) =>
      (ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
          .where((b) => b.account.id == accountId)
          .firstOrNull
          ?.account
          .name;

  String? _currencyOf(String? accountId) =>
      (ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
          .where((b) => b.account.id == accountId)
          .firstOrNull
          ?.account
          .currencyCode;

  Conversion get _conversion => Conversion(
    main:
        _currencyOf(_accountId) ??
        ref.read(profileProvider).value?.mainCurrencyCode ??
        Currencies.cop.code,
    other: _type == TransactionType.transfer ? _currencyOf(_toAccountId) : null,
    chosen: _exchange.currency,
  );

  /// La regla recién creada, si hay que llevarla al calendario (D98).
  String? _forCalendar;

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop(_forCalendar ?? true);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  Future<void> _save({bool toCalendar = false}) async {
    final typed = MoneyFormatter.tryParse(
      _amount.text,
      Currencies.byCode(_conversion.currency),
    );
    if (typed == null || !typed.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    if (_accountId == null) {
      setState(() => _error = 'Selecciona una cuenta.');
      return;
    }
    final Money amount;
    final CurrencyExchange? exchange;
    try {
      (:amount, :exchange) = _exchange.resolve(_conversion, typed);
    } on DomainException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    if (_savings && _description.text.trim().isEmpty) {
      setState(() => _error = 'Escribe un nombre para el aporte.');
      return;
    }
    if (_savings && _toAccountId == null) {
      setState(() => _error = 'Elige dónde se guarda el ahorro.');
      return;
    }
    final input = RecurringInput(
      type: _type,
      amount: amount,
      accountId: _accountId!,
      toAccountId: _type == TransactionType.transfer ? _toAccountId : null,
      categoryId: _type == TransactionType.transfer ? null : _categoryId,
      description: _description.text,
      frequency: _frequency,
      startDate: _start,
      // Un aporte terminado sigue terminado (D101).
      endDate: _savings ? _rule?.endDate : _end,
      isAutomatic: !_savings && _automatic,
      priority: _priority,
      isSavings: _savings,
      exchange: exchange,
      debitCardId: _validDebitCardId,
    );
    final repo = ref.read(recurringRepositoryProvider);
    final today = ref.today;
    await _run(() async {
      if (_rule case final rule?) {
        await repo.update(rule.id, input, today: today);
      } else {
        final id = await repo.create(input, today: today);
        if (toCalendar) _forCalendar = id;
      }
      if (_automatic) await _registerDue();
    });
  }

  /// Lo automático que vence hoy se registra ya, sin esperar a que la app se
  /// vuelva a abrir (D85).
  Future<void> _registerDue() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final count = await ref
          .read(recurringRepositoryProvider)
          .generateAutomatic(ref.today);
      if (count == 0) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            count == 1
                ? 'Se registró: 1 movimiento recurrente'
                : 'Se registró: $count movimientos recurrentes',
          ),
        ),
      );
    } on Object catch (e) {
      // La regla ya quedó guardada: se reintenta al abrir la app.
      debugPrint('Recurrentes automáticos: ${e.runtimeType}');
    }
  }

  /// La próxima ocurrencia si se guardara así.
  LocalDate _nextDate(LocalDate today) {
    final rule = _rule;
    LocalDate? last;
    for (final t
        in ref.read(transactionsProvider).value ?? const <TransactionView>[]) {
      if (rule != null &&
          t.recurringRuleId == rule.id &&
          (last == null || t.date.isAfter(last))) {
        last = t.date;
      }
    }
    return RecurrenceRules.nextAfterSave(
      current: _rule,
      startDate: _start,
      frequency: _frequency,
      isAutomatic: _automatic,
      today: today,
      lastRecorded: last,
    );
  }

  /// Se acaba de volver automática y tiene fechas pasadas: esas no se
  /// registran.
  bool _dropsPast(LocalDate today) =>
      _automatic &&
      !(_rule?.isAutomatic ?? false) &&
      (_rule?.nextDate ?? _start).isBefore(today);

  /// Al reactivar, la próxima ocurrencia pasa a ser la primera desde hoy.
  Future<void> _setPaused(bool paused) => _run(() async {
    await ref
        .read(recurringRepositoryProvider)
        .setPaused(_rule!.id, paused: paused, today: ref.today);
    if (!paused && _rule!.isAutomatic) await _registerDue();
  });

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: '¿Eliminar "${_rule!.title}"?',
      message:
          'Ya no se repetirá. Los movimientos que ya registró se conservan.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (ok) {
      await _run(() => ref.read(recurringRepositoryProvider).delete(_rule!.id));
    }
  }

  /// Terminar un aporte conserva su historial (D101).
  Future<void> _finish() async {
    final ok = await confirmAction(
      context,
      title: '¿Terminar "${_rule!.title}"?',
      message:
          'No se programarán más aportes. Los que ya confirmaste se quedan '
          'en tus movimientos y en el historial; lo que faltaba confirmar se '
          'descarta.',
      confirmLabel: 'Terminar',
      destructive: true,
    );
    if (ok) {
      await _run(() => ref.read(recurringRepositoryProvider).finish(_rule!.id));
    }
  }

  Future<LocalDate?> _pick(LocalDate initial) async {
    final picked = await showSoftDatePicker(
      context: context,
      initialDate: initial.toDateTime(),
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    return picked == null ? null : LocalDate.fromDateTime(picked);
  }

  /// Crea una categoría del tipo del recurrente y la deja elegida.
  Future<void> _newCategory(CategoryKind kind) async {
    final id = await showCategoryEditor(context, kind: kind, lockKind: true);
    if (id != null && mounted) setState(() => _categoryId = id);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.today;
    ref
      ..watch(accountBalancesProvider)
      ..watch(categoriesProvider)
      ..watch(debitCardsProvider);
    final kind = _type == TransactionType.income
        ? CategoryKind.income
        : CategoryKind.expense;
    final categories = [
      for (final c in ref.read(categoriesProvider).value ?? const <Category>[])
        if (c.kind == kind && (!c.isArchived || c.id == _categoryId)) c,
    ];
    final sources = _accounts(destination: false);
    final destinations = _accounts(destination: true);
    final next = _nextDate(today);
    final isOver = _end != null && next.isAfter(_end!);

    return SheetForm(
      error: _error,
      footer: Row(
        children: [
          if (_isEditing) ...[
            IconButton.outlined(
              tooltip: _rule!.isPaused ? 'Reactivar' : 'Pausar',
              onPressed: _saving
                  ? null
                  : () => unawaited(_setPaused(!_rule!.isPaused)),
              icon: Icon(
                _rule!.isPaused ? Icons.play_arrow_outlined : Icons.pause,
              ),
            ),
            const SizedBox(width: 8),
            if (_savings)
              IconButton.outlined(
                key: const Key('finish-savings'),
                tooltip: 'Terminar aporte',
                onPressed: _saving || _rule!.isFinished
                    ? null
                    : () => unawaited(_finish()),
                icon: const Icon(Icons.stop_circle_outlined),
                color: theme.colorScheme.error,
              )
            else
              IconButton.outlined(
                tooltip: 'Eliminar regla',
                onPressed: _saving ? null : () => unawaited(_delete()),
                icon: const Icon(Icons.delete_outline),
                color: theme.colorScheme.error,
              ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton(
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(_isEditing ? 'Guardar cambios' : 'Crear'),
            ),
          ),
        ],
      ),
      children: [
        Text(switch ((_savings, _isEditing)) {
          (true, true) => 'Editar aporte a ahorros',
          (true, false) => 'Nuevo aporte a ahorros',
          (false, true) => 'Editar recurrente',
          (false, false) => 'Nuevo movimiento recurrente',
        }, style: theme.textTheme.titleLarge),
        if (_rule?.isPaused ?? false) ...[
          const SizedBox(height: 12),
          Card(
            margin: EdgeInsets.zero,
            color: theme.colorScheme.secondaryContainer,
            child: ListTile(
              leading: const Icon(Icons.pause_circle_outline),
              title: const Text('En pausa'),
              subtitle: const Text(
                'No genera pendientes ni registros hasta que lo reactives.',
              ),
              trailing: FilledButton.tonal(
                key: const Key('resume-rule'),
                onPressed: _saving ? null : () => unawaited(_setPaused(false)),
                child: const Text('Reactivar'),
              ),
            ),
          ),
        ],
        if (!_savings) ...[
          const SizedBox(height: 16),
          SegmentedButton<TransactionType>(
            segments: const [
              ButtonSegment(
                value: TransactionType.expense,
                label: Text('Gasto'),
              ),
              ButtonSegment(
                value: TransactionType.income,
                label: Text('Ingreso'),
              ),
              ButtonSegment(
                value: TransactionType.transfer,
                label: Text('Transferir'),
              ),
            ],
            selected: {_type},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() {
              _type = s.first;
              _categoryId = null;
              _error = null;
            }),
          ),
        ],
        const SizedBox(height: 16),
        CurrencyAmountField(
          key: const Key('recurring-amount'),
          controller: _amount,
          conversion: _conversion,
          onCurrency: (code) => setState(() => _exchange.currency = code),
          label: _savings ? 'Cantidad por aporte' : 'Importe habitual',
        ),
        ExchangeSection(
          form: _exchange,
          conversion: _conversion,
          amount: _amount,
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('recurring-description'),
          controller: _description,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: _savings ? 'Nombre del aporte' : 'Descripción',
            hintText: _savings
                ? 'Fondo de emergencia, Viaje, Colchón…'
                : 'Arriendo, Netflix, Salario…',
            counterText: '',
          ),
        ),
        if (_type != TransactionType.transfer) ...[
          const SizedBox(height: 12),
          Text('Categoría', style: theme.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final c in categories)
                ChoiceChip(
                  label: EmojiText('${c.emoji} ${c.name}'),
                  selected: c.id == _categoryId,
                  onSelected: (_) => setState(() => _categoryId = c.id),
                ),
              // Igual que en el registro: crea la categoría (la misma tabla
              // de Ajustes > Categorías) y la deja elegida.
              ActionChip(
                key: const Key('new-category'),
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('Nueva'),
                onPressed: () => unawaited(_newCategory(kind)),
              ),
            ],
          ),
        ],
        if (_type == TransactionType.expense) ...[
          const SizedBox(height: 16),
          _PriorityField(
            value: _priority,
            onChanged: (p) => setState(() => _priority = p),
          ),
        ],
        const SizedBox(height: 12),
        _AccountField(
          label: switch (_type) {
            _ when _savings => 'Sale de',
            TransactionType.income => 'Recibido en',
            TransactionType.transfer => 'Desde',
            _ => 'Pagado con',
          },
          value: _accountId,
          options: _type == TransactionType.income ? destinations : sources,
          onChanged: (id) => setState(() {
            if (id != _accountId) _debitCardId = null;
            _accountId = id;
          }),
        ),
        if (_cardOptions() case final cards when cards.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Se cobra en', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ChoiceChip(
                key: const Key('recurring-card-none'),
                label: Text(_nameOf(_accountId) ?? 'La cuenta'),
                selected: _validDebitCardId == null,
                onSelected: (_) => setState(() => _debitCardId = null),
              ),
              for (final c in cards)
                ChoiceChip(
                  key: Key('recurring-card-${c.id}'),
                  // El ícono ya está: el chulo se dibujaría encima.
                  showCheckmark: false,
                  avatar: const Icon(Icons.payment_outlined, size: 18),
                  label: Text(
                    c.isArchived ? '${c.label} (archivada)' : c.label,
                  ),
                  selected: c.id == _validDebitCardId,
                  onSelected: (_) => setState(() => _debitCardId = c.id),
                ),
            ],
          ),
        ],
        if (_type == TransactionType.transfer) ...[
          const SizedBox(height: 12),
          _AccountField(
            label: _savings ? 'Se guarda en' : 'Hacia',
            value: _toAccountId,
            options: destinations.where((a) => a.id != _accountId).toList(),
            onChanged: (id) => setState(() => _toAccountId = id),
          ),
        ],
        const SizedBox(height: 12),
        DropdownButtonFormField<RecurrenceFrequency>(
          borderRadius: BorderRadius.circular(AppRadii.field),
          isExpanded: true,
          initialValue: _frequency,
          decoration: const InputDecoration(labelText: 'Se repite'),
          items: [
            for (final f
                in _savings
                    ? RecurrenceRules.savingsFrequencies
                    : RecurrenceFrequency.values)
              DropdownMenuItem(value: f, child: Text(f.label)),
          ],
          onChanged: (f) {
            if (f != null) setState(() => _frequency = f);
          },
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ActionChip(
              avatar: const Icon(Icons.event_outlined, size: 18),
              label: Text(
                _savings && !_isEditing
                    ? 'Primer aporte: ${DateLabels.short(_start, today: today)}'
                    : 'Desde ${DateLabels.short(_start, today: today)}',
              ),
              onPressed: () => unawaited(() async {
                final d = await _pick(_start);
                if (d != null) setState(() => _start = d);
              }()),
            ),
            if (!_savings)
              InputChip(
                avatar: const Icon(Icons.event_busy_outlined, size: 18),
                label: Text(
                  _end == null
                      ? 'Sin fecha final'
                      : 'Hasta ${DateLabels.short(_end!, today: today)}',
                ),
                onPressed: () => unawaited(() async {
                  final d = await _pick(_end ?? _start);
                  if (d != null) setState(() => _end = d);
                }()),
                onDeleted: _end == null
                    ? null
                    : () => setState(() => _end = null),
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          [
            isOver
                ? 'Ya no se repite: la fecha final es anterior.'
                : 'Próxima fecha: ${DateLabels.short(next, today: today)}.',
            if (_dropsPast(today))
              'Las anteriores a hoy no se registran: si alguna falta, '
                  'agrégala como un movimiento.',
          ].join(' '),
          key: const Key('recurring-next'),
          style: theme.textTheme.bodySmall,
        ),
        if (_savings) ...[
          const SizedBox(height: 12),
          _SavingsExplanation(
            amount: _amount.text,
            currency: _conversion.currency,
            frequency: _frequency,
            from: _nameOf(_accountId),
            to: _nameOf(_toAccountId),
            next: isOver ? null : next,
            today: today,
          ),
          if (_history case final history?) ...[
            const SizedBox(height: 12),
            _SavingsHistory(history: history, rule: _rule!, today: today),
          ],
        ] else
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Registrar automáticamente'),
            subtitle: Text(
              _automatic
                  ? 'Se registra solo con el importe habitual al abrir la app.'
                  : 'Te lo recordará para que lo confirmes con el importe real.',
            ),
            value: _automatic,
            onChanged: (v) => setState(() => _automatic = v),
          ),
        // Uno nuevo se guarda primero: el evento sale del pago guardado (D98).
        if (_rule == null &&
            _type == TransactionType.expense &&
            (ref.watch(calendarAvailableProvider).value ?? false)) ...[
          const SizedBox(height: 4),
          OutlinedButton.icon(
            key: const Key('save-to-calendar'),
            onPressed: _saving
                ? null
                : () => unawaited(_save(toCalendar: true)),
            icon: const Icon(Icons.event_available_outlined),
            label: const Text('Guardar y agregar al calendario'),
          ),
        ],
        // Con lo guardado: el evento es el del pago tal como está (D86).
        if (_rule case final rule?
            when CalendarEvents.canAdd(rule) &&
                (ref.watch(calendarAvailableProvider).value ?? false)) ...[
          const SizedBox(height: 4),
          OutlinedButton.icon(
            key: const Key('add-to-calendar'),
            onPressed: () => unawaited(showCalendarEventSheet(context, rule)),
            icon: const Icon(Icons.event_available_outlined),
            label: const Text('Agregar al calendario'),
          ),
        ],
        if (_rule case final rule? when _type != TransactionType.transfer) ...[
          const SizedBox(height: 8),
          RecurringAliasesField(ruleId: rule.id),
        ],
      ],
    );
  }
}

/// Lo que hará el aporte, con los datos del formulario (D101).
class _SavingsExplanation extends StatelessWidget {
  const _SavingsExplanation({
    required this.amount,
    required this.currency,
    required this.frequency,
    required this.from,
    required this.to,
    required this.next,
    required this.today,
  });

  final String amount;
  final String currency;
  final RecurrenceFrequency frequency;
  final String? from;
  final String? to;
  final LocalDate? next;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final money = MoneyFormatter.tryParse(amount, Currencies.byCode(currency));
    final how = switch (frequency) {
      RecurrenceFrequency.weekly => 'Cada semana',
      RecurrenceFrequency.semimonthly =>
        'Cada quincena (el 15 y el último día)',
      _ => 'Cada mes',
    };
    final what = money != null && money.isPositive
        ? MoneyFormatter.format(money)
        : 'la cantidad que elijas';
    Widget line(IconData icon, String text) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
    return Card(
      key: const Key('savings-explanation'),
      margin: EdgeInsets.zero,
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Así funciona', style: theme.textTheme.titleSmall),
            Text(
              'Un aporte fijo te ayuda a crear el hábito de ahorrar, sin '
              'metas ni montos finales.',
              style: theme.textTheme.bodySmall,
            ),
            line(Icons.savings_outlined, '$how apartarás $what.'),
            line(
              Icons.swap_horiz,
              'Sale de ${from ?? 'la cuenta que elijas'} y se guarda en '
              '${to ?? 'la cuenta de ahorro que elijas'}.',
            ),
            line(
              Icons.notifications_none,
              next == null
                  ? 'Nada se descuenta solo: cada aporte te espera en "Por '
                        'confirmar".'
                  : 'Nada se descuenta solo: el '
                        '${DateLabels.short(next!, today: today)} el aporte te '
                        'espera en "Por confirmar".',
            ),
            line(
              Icons.check_circle_outline,
              'Tú lo confirmas, cambias la cantidad o lo omites. Mientras '
              'espera, tus saldos no cambian.',
            ),
            line(
              Icons.account_balance_wallet_outlined,
              'Es dinero que pasa entre tus cuentas: no es un gasto y tu '
              'patrimonio sigue igual.',
            ),
          ],
        ),
      ),
    );
  }
}

/// Los aportes confirmados y omitidos, y los que esperan (D101).
class _SavingsHistory extends StatelessWidget {
  const _SavingsHistory({
    required this.history,
    required this.rule,
    required this.today,
  });

  final Stream<List<RecurringOccurrence>> history;
  final RecurringRule rule;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final waiting = rule.isActive
        ? RecurrenceRules.occurrencesUntil(rule, today).length
        : 0;
    return StreamBuilder<List<RecurringOccurrence>>(
      stream: history,
      builder: (context, snapshot) {
        final items = snapshot.data ?? const <RecurringOccurrence>[];
        final confirmed = [
          for (final o in items)
            if (o.status == OccurrenceStatus.confirmed) o,
        ];
        return Column(
          key: const Key('savings-history'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Historial', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Text(
              [
                if (confirmed.length == 1)
                  '1 confirmado'
                else
                  '${confirmed.length} confirmados',
                '${items.length - confirmed.length} omitidos',
                if (waiting > 0) '$waiting por confirmar',
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
            for (final o in items.take(6))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  o.status == OccurrenceStatus.confirmed
                      ? Icons.check_circle_outline
                      : Icons.remove_circle_outline,
                  color: o.status == OccurrenceStatus.confirmed
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                ),
                title: Text(DateLabels.short(o.date, today: today)),
                subtitle: Text(o.status.label),
                trailing: switch (o.amount) {
                  final m? => Text(MoneyFormatter.format(m)),
                  null => null,
                },
              ),
          ],
        );
      },
    );
  }
}

class _AccountField extends StatelessWidget {
  const _AccountField({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final String? value;
  final List<Account> options;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final valid = options.any((a) => a.id == value) ? value : null;
    return DropdownButtonFormField<String>(
      borderRadius: BorderRadius.circular(AppRadii.field),
      key: ValueKey('$label-$valid-${options.length}'),
      isExpanded: true,
      initialValue: valid,
      decoration: InputDecoration(labelText: label),
      items: [
        for (final a in options)
          DropdownMenuItem(
            value: a.id,
            child: Text(a.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

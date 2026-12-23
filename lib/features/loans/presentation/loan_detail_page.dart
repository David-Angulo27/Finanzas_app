import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan.dart';
import '../../../domain/sharing/share_summary.dart';
import '../../../shared/widgets/dialogs.dart';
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
import 'loan_editor.dart';
import 'loan_payment_sheet.dart';

/// "Cuota 5 de 36 · $ 420.000" y, debajo, "Vence 15 ene".
String loanNextLabel(Loan loan, LocalDate today, {bool withAmount = true}) {
  final next = loan.next;
  if (next == null) return 'Pagado';
  final when = DateLabels.short(next.dueDate, today: today).toLowerCase();
  final what = [
    next.number <= loan.installmentCount
        ? 'Cuota ${next.number} de ${loan.installmentCount}'
        : 'Lo que falta',
    if (withAmount) MoneyFormatter.format(next.total),
  ].join(' · ');
  return '$what\n${loan.isOverdue(today) ? 'Venció' : 'Vence'} $when';
}

/// Detalle de un préstamo: lo que se debe, la próxima cuota, el plan de
/// pagos y sus movimientos.
class LoanDetailPage extends ConsumerStatefulWidget {
  const LoanDetailPage({required this.loanId, super.key});

  final String loanId;

  @override
  ConsumerState<LoanDetailPage> createState() => _LoanDetailPageState();
}

class _LoanDetailPageState extends ConsumerState<LoanDetailPage> {
  /// Cuotas que se muestran al entrar.
  static const _few = 6;
  bool _showAll = false;

  Future<void> _edit(Loan loan) async {
    final result = await showLoanEditor(context, existing: loan);
    if ((result?.deleted ?? false) && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final loans = ref.watch(loansProvider);
    final loan = loans.value?.where((l) => l.id == widget.loanId).firstOrNull;
    if (loan == null) {
      return Scaffold(
        appBar: const GlassAppBar(),
        body: Center(
          child: loans.isLoading
              ? const CircularProgressIndicator()
              : const Text('El préstamo no existe.'),
        ),
      );
    }
    final today = ref.today;
    final archived = loan.account.isArchived;
    final schedule = loan.schedule;
    final shown = _showAll ? schedule : schedule.take(_few).toList();
    final movements =
        (ref.watch(transactionsProvider).value ?? const <TransactionView>[])
            .where(
              (t) =>
                  t.loanSplit?.loanId == loan.id ||
                  t.lines.any((l) => l.accountId == loan.id),
            )
            .toList();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: Text(loan.name),
        actions: [
          IconButton(
            key: const Key('loan-share'),
            tooltip: 'Compartir',
            icon: const Icon(Icons.share_outlined),
            onPressed: () =>
                unawaited(showSharePreview(context, ShareRules.ofLoan(loan))),
          ),
          if (!archived)
            IconButton(
              tooltip: 'Conciliar con el extracto',
              icon: const Icon(Icons.fact_check_outlined),
              onPressed: () =>
                  unawaited(showReconcileSheet(context, loan.account)),
            ),
          IconButton(
            tooltip: 'Editar préstamo',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => unawaited(_edit(loan)),
          ),
        ],
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          _Summary(loan: loan, schedule: schedule, today: today),
          const SizedBox(height: 12),
          if (archived)
            const Card(
              child: ListTile(
                leading: Icon(Icons.archive_outlined),
                title: Text('Préstamo archivado'),
                subtitle: Text(
                  'Reactívalo desde "Editar" para volver a usarlo.',
                ),
              ),
            )
          else if (!loan.isPaidOff) ...[
            FilledButton.icon(
              key: const Key('loan-pay'),
              onPressed: () => unawaited(showLoanPaymentSheet(context, loan)),
              icon: const Icon(Icons.payments_outlined),
              label: const Text('Pagar cuota'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('loan-extra'),
              onPressed: () => unawaited(showLoanExtraSheet(context, loan)),
              icon: const Icon(Icons.trending_down),
              label: const Text('Abonar a capital'),
            ),
            // La cuota de cada mes en el calendario del teléfono (D98).
            if (ref.watch(calendarAvailableProvider).value ?? false) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('loan-calendar'),
                onPressed: () =>
                    unawaited(showLoanCalendarSheet(context, loan)),
                icon: const Icon(Icons.event_available_outlined),
                label: const Text('Agregar al calendario'),
              ),
            ],
          ],
          if (schedule.isNotEmpty) ...[
            const SizedBox(height: 24),
            Row(
              children: [
                const Expanded(child: _Header('Cuotas que faltan')),
                IconButton(
                  tooltip: '¿Cómo se calcula?',
                  icon: const Icon(Icons.info_outline),
                  onPressed: () => unawaited(
                    showInfoDialog(
                      context,
                      title: 'Cómo se paga un préstamo',
                      message:
                          'Cada cuota paga primero los intereses del mes, que '
                          'se calculan sobre lo que debes, y el seguro. El '
                          'resto baja tu deuda. Por eso al principio pagas '
                          'más intereses y al final más capital. Los '
                          'intereses y el seguro son gasto; el capital no, '
                          'porque es dinero que te habían prestado.\n\n'
                          'Es un cálculo: tu banco puede variar unos pesos. '
                          'Si lo que debes no coincide, usa "Conciliar con el '
                          'extracto", el ícono de arriba.',
                    ),
                  ),
                ),
              ],
            ),
            Card(
              child: Column(
                children: [
                  ...withDividers([
                    for (final i in shown)
                      _InstallmentTile(
                        installment: i,
                        count: loan.installmentCount,
                        today: today,
                      ),
                  ], indent: 16),
                  if (schedule.length > _few)
                    TextButton(
                      key: const Key('loan-show-all'),
                      onPressed: () => setState(() => _showAll = !_showAll),
                      child: Text(
                        _showAll
                            ? 'Ver menos'
                            : 'Ver las ${schedule.length} cuotas',
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          const _Header('Movimientos del préstamo'),
          if (movements.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 4, vertical: 8),
              child: Text('Aún no has registrado pagos.'),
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
  const _Summary({
    required this.loan,
    required this.schedule,
    required this.today,
  });

  final Loan loan;
  final List<LoanInstallment> schedule;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final terms = loan.terms;
    final interestLeft = LoanRules.interestOf(schedule, loan.currencyCode);
    final percent = (loan.progress * 100).floor();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Te falta por pagar', style: theme.textTheme.labelLarge),
            MoneyText(
              loan.pending,
              tone: loan.isPaidOff ? MoneyTone.neutral : MoneyTone.debt,
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Semantics(
              label: 'Pagado $percent por ciento',
              child: LinearProgressIndicator(
                value: loan.progress,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                color: colors.income,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Ya pagaste ${MoneyFormatter.format(loan.paidCapital)} de '
              '${MoneyFormatter.format(terms.principal)} ($percent %)',
              style: theme.textTheme.bodyMedium,
            ),
            const Divider(height: 32),
            if (loan.next case final next?) ...[
              Text(
                next.number <= loan.installmentCount
                    ? 'Cuota ${next.number} de ${loan.installmentCount}'
                    : 'Lo que falta',
                style: theme.textTheme.labelMedium,
              ),
              MoneyText(next.total, style: theme.textTheme.titleLarge),
              Text(
                '${loan.isOverdue(today) ? 'Venció' : 'Vence'}: '
                '${DateLabels.short(next.dueDate, today: today)}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: loan.isOverdue(today) ? colors.warning : null,
                ),
              ),
            ] else
              Text(
                'Terminaste de pagar este préstamo.',
                style: theme.textTheme.titleMedium,
              ),
            const SizedBox(height: 12),
            for (final line in [
              terms.rate == null
                  ? 'Sin intereses'
                  : 'Tasa ${terms.rate!.label}',
              if (terms.insurance.isPositive)
                'Seguro ${MoneyFormatter.format(terms.insurance)} en cada '
                    'cuota',
              if (loan.lastDue case final end?)
                'Terminas en '
                    '${DateLabels.monthYear(YearMonth.of(end)).toLowerCase()}',
              if (interestLeft.isPositive)
                'Faltan unos ${MoneyFormatter.format(interestLeft)} de '
                    'intereses',
              if (loan.costPaid.isPositive)
                'Llevas ${MoneyFormatter.format(loan.costPaid)} pagados en '
                    'intereses y seguro',
            ])
              Text(line, style: theme.textTheme.bodySmall),
          ],
        ),
      ),
    );
  }
}

class _InstallmentTile extends StatelessWidget {
  const _InstallmentTile({
    required this.installment,
    required this.count,
    required this.today,
  });

  final LoanInstallment installment;
  final int count;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final i = installment;
    final overdue = i.dueDate.isBefore(today);
    final slots = amountSlots(
      context,
      subtitle: Text(
        'Capital ${MoneyFormatter.format(i.capital)} · '
        '${i.insurance.isPositive ? 'gasto' : 'intereses'} '
        '${MoneyFormatter.format(i.cost)}',
      ),
      amount: MoneyText(i.total, style: theme.textTheme.titleSmall),
    );
    return ListTile(
      dense: true,
      title: Text(
        '${i.number <= count ? 'Cuota ${i.number}' : 'Lo que falta'} · '
        '${DateLabels.numeric(i.dueDate)}',
        style: overdue
            ? TextStyle(color: FinanceColors.of(context).warning)
            : null,
      ),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
    );
  }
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

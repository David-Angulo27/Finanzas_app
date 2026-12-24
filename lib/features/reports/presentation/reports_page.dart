import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/theme/report_chart_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/ledger/gmf.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan.dart';
import '../../../domain/reports/reports.dart';
import '../../../shared/widgets/chart_card.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../budgets/presentation/budgets_page.dart';
import 'report_charts.dart';

/// Informes (punto 27): ingresos y gastos, categorías, comparación de meses,
/// cuentas y tarjetas, evolución de saldo y deuda, presupuestos y cuotas.
/// Todo se calcula en `ReportRules` a partir de los movimientos en vivo.
class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  ReportRange _range = ReportRange.last6;
  String? _currency;

  @override
  Widget build(BuildContext context) {
    final today = ref.today;
    final txs =
        ref.watch(transactionsProvider).value ?? const <TransactionView>[];
    final accounts = [
      for (final b
          in ref.watch(accountBalancesProvider).value ??
              const <AccountBalance>[])
        b.account,
    ];
    final cards = ref.watch(cardsProvider).value ?? const <CardSummary>[];
    final main = ref.watch(profileProvider).value?.mainCurrencyCode;
    final currencies = {
      ?main,
      for (final a in accounts) a.currencyCode,
    }.toList();
    final currency = currencies.contains(_currency)
        ? _currency!
        : (currencies.firstOrNull ?? 'COP');
    final period = _range.periodAt(today);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Informes'), large: true),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 0, 16, 32)),
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final r in ReportRange.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(r.label),
                      selected: r == _range,
                      onSelected: (_) => setState(() => _range = r),
                    ),
                  ),
              ],
            ),
          ),
          if (currencies.length > 1) ...[
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final c in currencies)
                  ChoiceChip(
                    label: Text(c),
                    selected: c == currency,
                    onSelected: (_) => setState(() => _currency = c),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (txs.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 48),
              child: Text(
                'Aún no hay movimientos. Los informes aparecen cuando '
                'registres ingresos y gastos.',
                textAlign: TextAlign.center,
              ),
            )
          else ...[
            _FlowsCard(txs: txs, period: period, currency: currency),
            _CategoriesCard(txs: txs, period: period, currency: currency),
            _ComparisonCard(txs: txs, month: period.to, currency: currency),
            _PaymentCard(txs: txs, period: period, currency: currency),
            _EvolutionCard(
              accounts: accounts,
              txs: txs,
              period: period.atLeast(6),
              currency: currency,
              series: BalanceSeries.available,
              today: today,
            ),
            _EvolutionCard(
              accounts: accounts,
              txs: txs,
              period: period.atLeast(6),
              currency: currency,
              series: BalanceSeries.debt,
              today: today,
            ),
            _BudgetsCard(month: period.to, currency: currency),
            _InstallmentsCard(cards: cards, currency: currency),
            _LoansCard(txs: txs, period: period, currency: currency),
            _AdvancesCard(txs: txs, period: period, currency: currency),
            _SavingsCard(txs: txs, period: period, currency: currency),
          ],
        ],
      ),
    );
  }
}

/// Tarjeta de una sección con título.
class _Section extends StatelessWidget {
  const _Section({
    required this.title,
    required this.children,
    this.trailing,
    this.sectionKey,
  });

  final String title;
  final Widget? trailing;
  final List<Widget> children;
  final Key? sectionKey;

  @override
  Widget build(BuildContext context) {
    return Padding(
      key: sectionKey,
      padding: const EdgeInsets.only(bottom: 16),
      // Sombra ya difuminada como imagen y sin recorte: difuminar y recortar
      // en cada cuadro era lo que más costaba al deslizar Informes.
      child: ChartCard(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      style: AppTypography.sectionTitle(context),
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure(this.label, this.money, {this.tone = MoneyTone.neutral});

  final String label;
  final Money money;
  final MoneyTone tone;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelMedium),
      FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: MoneyText(
          money,
          tone: tone,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
    ],
  );
}

/// Tabla de meses: la vista accesible de los gráficos.
class _MonthTable extends StatelessWidget {
  const _MonthTable({required this.columns, required this.rows});

  final List<String> columns;
  final List<(YearMonth, List<Money>)> rows;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget cell(String text, {bool header = false, bool first = false}) =>
        Expanded(
          flex: first ? 3 : 4,
          child: Text(
            text,
            textAlign: first ? TextAlign.start : TextAlign.end,
            style: header
                ? theme.textTheme.labelMedium
                : theme.textTheme.bodyMedium?.copyWith(
                    fontFeatures: AppTypography.tabular,
                  ),
          ),
        );
    return Column(
      children: [
        Row(
          children: [
            cell('Mes', header: true, first: true),
            for (final c in columns) cell(c, header: true),
          ],
        ),
        const Divider(),
        for (final (month, values) in rows.reversed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 3),
            child: Row(
              children: [
                cell(DateLabels.monthShort(month, withYear: true), first: true),
                for (final v in values) cell(MoneyFormatter.format(v)),
              ],
            ),
          ),
      ],
    );
  }
}

/// Botón "Ver tabla" / "Ver gráfico".
class _TableToggle extends StatelessWidget {
  const _TableToggle({required this.showTable, required this.onChanged});

  final bool showTable;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: showTable ? 'Ver gráfico' : 'Ver tabla',
    onPressed: () => onChanged(!showTable),
    icon: Icon(showTable ? Icons.bar_chart : Icons.table_rows_outlined),
  );
}

class _FlowsCard extends StatefulWidget {
  const _FlowsCard({
    required this.txs,
    required this.period,
    required this.currency,
  });

  final List<TransactionView> txs;
  final ReportPeriod period;
  final String currency;

  @override
  State<_FlowsCard> createState() => _FlowsCardState();
}

class _FlowsCardState extends State<_FlowsCard> {
  int? _selected;
  bool _table = false;

  @override
  void didUpdateWidget(_FlowsCard old) {
    super.didUpdateWidget(old);
    if (old.period != widget.period) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ReportChartColors.of(context);
    final flows = ReportRules.monthlyFlows(
      widget.txs,
      period: widget.period,
      currencyCode: widget.currency,
    );
    final total = ReportRules.total(flows, widget.currency);
    // El cuatro por mil del período (D106): ya está en los gastos.
    final gmf = ReportRules.gmfPaid(
      widget.txs,
      period: widget.period,
      currencyCode: widget.currency,
    );
    final selected = _selected ?? flows.length - 1;
    final pick = flows[selected];
    final series = [
      ChartSeries(
        label: 'Ingresos',
        tone: colors.income,
        values: [for (final f in flows) f.income],
      ),
      ChartSeries(
        label: 'Gastos',
        tone: colors.expense,
        values: [for (final f in flows) f.expense],
      ),
    ];
    return _Section(
      sectionKey: const Key('report-flows'),
      title: 'Ingresos y gastos',
      trailing: flows.length > 1
          ? _TableToggle(
              showTable: _table,
              onChanged: (v) => setState(() => _table = v),
            )
          : null,
      children: [
        Row(
          children: [
            Expanded(child: _Figure('Ingresos', total.income)),
            Expanded(child: _Figure('Gastos', total.expense)),
            Expanded(
              child: _Figure(
                total.net.isNegative ? 'Faltó' : 'Ahorro',
                total.net,
                tone: MoneyTone.signed,
              ),
            ),
          ],
        ),
        if (gmf.isPositive) ...[
          const SizedBox(height: 8),
          Text(
            '${Gmf.label} pagado: ${MoneyFormatter.format(gmf)} (incluido en '
            'los gastos)',
            key: const Key('report-gmf'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        if (flows.length > 1) ...[
          const SizedBox(height: 16),
          if (_table)
            _MonthTable(
              columns: const ['Ingresos', 'Gastos', 'Neto'],
              rows: [
                for (final f in flows) (f.month, [f.income, f.expense, f.net]),
              ],
            )
          else ...[
            ChartLegend(series: series),
            const SizedBox(height: 8),
            MonthBarChart(
              months: [for (final f in flows) f.month],
              series: series,
              selected: selected,
              onSelect: (i) => setState(() => _selected = i),
              semanticsLabel:
                  'Ingresos y gastos por mes. '
                  '${[for (final f in flows) '${DateLabels.monthYear(f.month)}: ingresos ${MoneyFormatter.format(f.income)}, gastos ${MoneyFormatter.format(f.expense)}'].join('. ')}',
            ),
            const SizedBox(height: 8),
            Text(
              '${DateLabels.monthYear(pick.month)}: ingresos '
              '${MoneyFormatter.format(pick.income)} · gastos '
              '${MoneyFormatter.format(pick.expense)} · neto '
              '${MoneyFormatter.format(pick.net)}',
              key: const Key('flows-readout'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ],
      ],
    );
  }
}

class _CategoriesCard extends StatefulWidget {
  const _CategoriesCard({
    required this.txs,
    required this.period,
    required this.currency,
  });

  final List<TransactionView> txs;
  final ReportPeriod period;
  final String currency;

  @override
  State<_CategoriesCard> createState() => _CategoriesCardState();
}

class _CategoriesCardState extends State<_CategoriesCard> {
  bool _income = false;

  @override
  Widget build(BuildContext context) {
    final colors = ReportChartColors.of(context);
    final tone = _income ? colors.income : colors.expense;
    final slices = ReportRules.byCategory(
      widget.txs,
      period: widget.period,
      currencyCode: widget.currency,
      income: _income,
    );
    return _Section(
      sectionKey: const Key('report-categories'),
      title: 'Por categoría',
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Gastos')),
            ButtonSegment(value: true, label: Text('Ingresos')),
          ],
          selected: {_income},
          showSelectedIcon: false,
          // El elegido toma el color de sus barras.
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: tone.soft,
            selectedForegroundColor: tone.onSoft,
          ),
          onSelectionChanged: (s) => setState(() => _income = s.first),
        ),
        const SizedBox(height: 8),
        if (slices.isEmpty)
          Text(
            _income
                ? 'Sin ingresos en el período.'
                : 'Sin gastos en el '
                      'período.',
          )
        else
          ShareBars(
            tone: tone,
            rows: [
              for (final s in slices)
                (
                  label: [?s.emoji, s.label].join(' '),
                  amount: s.amount,
                  percent: s.percent,
                ),
            ],
          ),
      ],
    );
  }
}

class _ComparisonCard extends StatelessWidget {
  const _ComparisonCard({
    required this.txs,
    required this.month,
    required this.currency,
  });

  final List<TransactionView> txs;
  final YearMonth month;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = ReportChartColors.of(context);
    final c = ReportRules.compareMonths(
      txs,
      month: month,
      currencyCode: currency,
    );
    final before = DateLabels.monthYear(month.previous).split(' ').first;

    Widget row(String label, Money now, Money prev, {bool spending = true}) {
      final diff = now - prev;
      final pct = prev.isZero ? null : (diff.minor * 100 / prev.minor).round();
      // Más gasto es "malo"; más ingreso es "bueno". Se dice en texto y con
      // flecha, no solo con color.
      final worse = spending ? diff.isPositive : diff.isNegative;
      final icon = diff.isZero
          ? Icons.remove
          : diff.isPositive
          ? Icons.arrow_upward
          : Icons.arrow_downward;
      final tone = worse ? colors.expense : colors.income;
      final change = diff.isZero
          ? 'igual'
          : '${diff.isPositive ? '+' : ''}${MoneyFormatter.compact(diff)}'
                '${pct == null ? '' : ' (${pct > 0 ? '+' : ''}$pct %)'}';
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Expanded(child: EmojiText(label, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  MoneyFormatter.format(now),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontFeatures: AppTypography.tabular,
                  ),
                ),
                const SizedBox(height: 5),
                _ChangePill(
                  icon: icon,
                  text: change,
                  background: diff.isZero ? colors.empty : tone.soft,
                  color: diff.isZero
                      ? theme.colorScheme.onSurfaceVariant
                      : tone.text,
                ),
              ],
            ),
          ],
        ),
      );
    }

    final line = Divider(height: 1, thickness: 1, color: colors.grid);
    final top = c.changes.where((x) => !x.difference.isZero).take(5);
    return _Section(
      sectionKey: const Key('report-comparison'),
      title: '${DateLabels.monthYear(month)} frente a $before',
      children: [
        row('Ingresos', c.current.income, c.previous.income, spending: false),
        line,
        row('Gastos', c.current.expense, c.previous.expense),
        if (top.isNotEmpty) ...[
          line,
          Padding(
            padding: const EdgeInsets.only(top: 16, bottom: 2),
            child: Text(
              'Mayores cambios en gastos',
              style: theme.textTheme.labelLarge,
            ),
          ),
          for (final (i, x) in top.indexed) ...[
            if (i > 0) line,
            row([?x.emoji, x.label].join(' '), x.current, x.previous),
          ],
        ],
      ],
    );
  }
}

/// Cuánto cambió una cifra: flecha y texto en una píldora pastel.
class _ChangePill extends StatelessWidget {
  const _ChangePill({
    required this.icon,
    required this.text,
    required this.background,
    required this.color,
  });

  final IconData icon;
  final String text;
  final Color background;
  final Color color;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: ShapeDecoration(
      color: background,
      shape: const StadiumBorder(),
    ),
    child: Padding(
      padding: const EdgeInsets.fromLTRB(7, 3, 9, 3),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: color),
          const SizedBox(width: 3),
          Text(
            text,
            style: Theme.of(context).textTheme.labelMedium
                ?.copyWith(color: color, fontFeatures: AppTypography.tabular),
          ),
        ],
      ),
    ),
  );
}

class _PaymentCard extends StatefulWidget {
  const _PaymentCard({
    required this.txs,
    required this.period,
    required this.currency,
  });

  final List<TransactionView> txs;
  final ReportPeriod period;
  final String currency;

  @override
  State<_PaymentCard> createState() => _PaymentCardState();
}

class _PaymentCardState extends State<_PaymentCard> {
  bool _cards = false;

  @override
  Widget build(BuildContext context) {
    final slices = (_cards ? ReportRules.byCard : ReportRules.byAccount)(
      widget.txs,
      period: widget.period,
      currencyCode: widget.currency,
    );
    return _Section(
      sectionKey: const Key('report-payment'),
      title: 'Gastos por medio de pago',
      children: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Cuentas')),
            ButtonSegment(value: true, label: Text('Tarjetas')),
          ],
          selected: {_cards},
          showSelectedIcon: false,
          onSelectionChanged: (s) => setState(() => _cards = s.first),
        ),
        const SizedBox(height: 8),
        if (slices.isEmpty)
          Text(
            _cards
                ? 'Sin compras con tarjeta en el período.'
                : 'Sin gastos desde cuentas en el período.',
          )
        else
          ShareBars(
            tone: ReportChartColors.of(context).expense,
            rows: [
              for (final s in slices)
                (label: s.label, amount: s.amount, percent: s.percent),
            ],
          ),
        if (!_cards)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Las compras con tarjeta débito cuentan en su banco; las de '
              'tarjeta de crédito, en "Tarjetas".',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}

class _EvolutionCard extends StatefulWidget {
  const _EvolutionCard({
    required this.accounts,
    required this.txs,
    required this.period,
    required this.currency,
    required this.series,
    required this.today,
  });

  final LocalDate today;
  final List<Account> accounts;
  final List<TransactionView> txs;
  final ReportPeriod period;
  final String currency;
  final BalanceSeries series;

  @override
  State<_EvolutionCard> createState() => _EvolutionCardState();
}

class _EvolutionCardState extends State<_EvolutionCard> {
  int? _selected;
  bool _table = false;

  @override
  void didUpdateWidget(_EvolutionCard old) {
    super.didUpdateWidget(old);
    if (old.period != widget.period) _selected = null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = ReportChartColors.of(context);
    final debt = widget.series == BalanceSeries.debt;
    final points = ReportRules.balanceEvolution(
      widget.accounts,
      widget.txs,
      period: widget.period,
      currencyCode: widget.currency,
      series: widget.series,
      today: widget.today,
    );
    final title = debt ? 'Evolución de la deuda' : 'Evolución del saldo';
    if (points.isEmpty) {
      return _Section(
        sectionKey: Key(debt ? 'report-debt' : 'report-balance'),
        title: title,
        children: [
          Text(
            debt
                ? 'No hay tarjetas ni deudas en esta moneda.'
                : 'No hay cuentas en esta moneda.',
          ),
        ],
      );
    }
    final selected = (_selected ?? points.length - 1).clamp(
      0,
      points.length - 1,
    );
    final pick = points[selected];
    final what = debt ? 'Deuda' : 'Disponible';
    return _Section(
      sectionKey: Key(debt ? 'report-debt' : 'report-balance'),
      title: title,
      trailing: _TableToggle(
        showTable: _table,
        onChanged: (v) => setState(() => _table = v),
      ),
      children: [
        if (_table)
          _MonthTable(
            columns: [what],
            rows: [
              for (final p in points) (p.month, [p.value]),
            ],
          )
        else ...[
          MonthLineChart(
            months: [for (final p in points) p.month],
            values: [for (final p in points) p.value],
            tone: debt ? colors.expense : colors.income,
            selected: selected,
            onSelect: (i) => setState(() => _selected = i),
            semanticsLabel:
                '$title. '
                '${[for (final p in points) '${DateLabels.monthYear(p.month)}: ${MoneyFormatter.format(p.value)}'].join('. ')}',
          ),
          const SizedBox(height: 8),
          Text(
            '$what al cierre de ${DateLabels.monthYear(pick.month)}: '
            '${MoneyFormatter.format(pick.value)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            debt
                ? 'Tarjetas de crédito, préstamos y lo que debes a personas.'
                : 'Efectivo, bancos y billeteras (sin tarjetas ni lo que te '
                      'deben).',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _BudgetsCard extends ConsumerWidget {
  const _BudgetsCard({required this.month, required this.currency});

  final YearMonth month;
  final String currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statuses = [
      for (final s in ref.watch(budgetStatusesProvider(month)))
        if (s.limit.currencyCode == currency) s,
    ];
    final current = month == YearMonth.of(ref.today);
    return _Section(
      sectionKey: const Key('report-budgets'),
      title: 'Presupuestos de ${DateLabels.monthYear(month)}',
      children: [
        if (statuses.isEmpty)
          const Text('No hay presupuestos en esta moneda.')
        else
          for (final s in statuses)
            BudgetCard(
              status: s,
              today: current ? ref.today : null,
              dense: true,
            ),
      ],
    );
  }
}

/// Préstamos: lo que se debe, lo que se ha pagado en el período y cuándo se
/// terminan. No aparece si no hay.
/// Avances de tarjeta (D100): financiación, aparte de los ingresos.
class _AdvancesCard extends ConsumerWidget {
  const _AdvancesCard({
    required this.txs,
    required this.period,
    required this.currency,
  });

  final List<TransactionView> txs;
  final ReportPeriod period;
  final String currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final totals = ReportRules.advances(
      txs,
      ref.watch(allInstallmentPlansProvider).value ??
          const <InstallmentPlanView>[],
      period: period,
      currencyCode: currency,
    );
    if (totals.isEmpty) return const SizedBox.shrink();
    return _Section(
      sectionKey: const Key('report-advances'),
      title: 'Avances',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _Figure('Recibiste', totals.received)),
            const SizedBox(width: 8),
            Expanded(child: _Figure('Debes', totals.pending)),
            const SizedBox(width: 8),
            Expanded(child: _Figure('Comisiones', totals.fees)),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          [
            '${totals.paidInstallments} cuotas pagadas',
            '${totals.pendingInstallments} pendientes',
            if (totals.interestLeft.isPositive)
              'faltan unos ${MoneyFormatter.format(totals.interestLeft)} de '
                  'intereses',
          ].join(' · '),
          style: theme.textTheme.bodySmall,
        ),
        for (final MapEntry(key: card, value: pending)
            in totals.pendingByCard.entries) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(card, maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 8),
              Text(MoneyFormatter.format(pending)),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'Un avance es dinero prestado: no cuenta como ingreso. Las '
          'comisiones y los intereses sí son gasto.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// Lo destinado al ahorro con los aportes fijos (D101).
class _SavingsCard extends StatelessWidget {
  const _SavingsCard({
    required this.txs,
    required this.period,
    required this.currency,
  });

  final List<TransactionView> txs;
  final ReportPeriod period;
  final String currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totals = ReportRules.savings(
      txs,
      period: period,
      currencyCode: currency,
    );
    if (totals.isEmpty) return const SizedBox.shrink();
    return _Section(
      sectionKey: const Key('report-savings'),
      title: 'Destinado al ahorro',
      children: [
        _Figure('Apartaste', totals.total, tone: MoneyTone.signed),
        const SizedBox(height: 4),
        Text(
          totals.count == 1
              ? '1 aporte confirmado'
              : '${totals.count} aportes confirmados',
          style: theme.textTheme.bodySmall,
        ),
        for (final MapEntry(key: account, value: amount)
            in totals.byAccount.entries) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Text(
                  account,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(MoneyFormatter.format(amount)),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'Sigue siendo tu dinero: pasa de una cuenta a otra, así que no '
          'cuenta como gasto. Solo suma lo que confirmaste.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _LoansCard extends ConsumerWidget {
  const _LoansCard({
    required this.txs,
    required this.period,
    required this.currency,
  });

  final List<TransactionView> txs;
  final ReportPeriod period;
  final String currency;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final loans = [
      for (final l in LoanRules.active(
        ref.watch(loansProvider).value ?? const <Loan>[],
      ))
        if (l.currencyCode == currency) l,
    ];
    final paid = ReportRules.loanPayments(
      txs,
      period: period,
      currencyCode: currency,
    );
    if (loans.isEmpty && paid.capital.isZero && paid.cost.isZero) {
      return const SizedBox.shrink();
    }
    final owed = loans.fold(Money.zero(currency), (s, l) => s + l.pending);
    return _Section(
      sectionKey: const Key('report-loans'),
      title: 'Préstamos',
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: _Figure('Debes', owed)),
            const SizedBox(width: 8),
            Expanded(child: _Figure('Bajaste la deuda', paid.capital)),
            const SizedBox(width: 8),
            Expanded(child: _Figure('Intereses', paid.cost)),
          ],
        ),
        for (final l in loans) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Text(
                  l.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Text(MoneyFormatter.format(l.pending)),
            ],
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: ReportBar(
              value: l.progress,
              tone: ReportChartColors.of(context).income,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              'Pagado ${(l.progress * 100).floor()} %',
              if (l.lastDue case final end?)
                'terminas en '
                    '${DateLabels.monthYear(YearMonth.of(end)).toLowerCase()}',
              if (LoanRules.interestOf(l.schedule, currency) case final left
                  when left.isPositive)
                'faltan unos ${MoneyFormatter.format(left)} de intereses',
            ].join(' · '),
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 8),
        Text(
          'Lo que bajaste y los intereses (con el seguro) son del período. '
          'Solo los intereses cuentan como gasto.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _InstallmentsCard extends ConsumerStatefulWidget {
  const _InstallmentsCard({required this.cards, required this.currency});

  final List<CardSummary> cards;
  final String currency;

  @override
  ConsumerState<_InstallmentsCard> createState() => _InstallmentsCardState();
}

class _InstallmentsCardState extends ConsumerState<_InstallmentsCard> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final today = ref.today;
    final points = ReportRules.pendingInstallments(
      widget.cards,
      currencyCode: widget.currency,
      today: today,
    );
    final total = [
      for (final c in widget.cards)
        if (c.account.currencyCode == widget.currency) c.pendingPrincipal,
    ].fold(Money.zero(widget.currency), (a, b) => a + b);
    // Por defecto, el primer mes con cuotas.
    final firstWithValue = points.indexWhere((p) => !p.value.isZero);
    final selected = _selected ?? (firstWithValue < 0 ? 0 : firstWithValue);
    return _Section(
      sectionKey: const Key('report-installments'),
      title: 'Cuotas pendientes',
      children: [
        if (total.isZero)
          const Text('No hay compras a cuotas pendientes.')
        else ...[
          _Figure('Capital pendiente en cuotas', total),
          const SizedBox(height: 12),
          MonthBarChart(
            months: [for (final p in points) p.month],
            series: [
              ChartSeries(
                label: 'Cuotas',
                tone: ReportChartColors.of(context).expense,
                values: [for (final p in points) p.value],
              ),
            ],
            selected: selected,
            onSelect: (i) => setState(() => _selected = i),
            semanticsLabel:
                'Cuotas por mes. '
                '${[for (final p in points)
                  if (!p.value.isZero) '${DateLabels.monthYear(p.month)}: ${MoneyFormatter.format(p.value)}'].join('. ')}',
          ),
          const SizedBox(height: 8),
          Text(
            '${DateLabels.monthYear(points[selected].month)}: '
            '${MoneyFormatter.format(points[selected].value)}',
            key: const Key('installments-readout'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            'Solo capital. Las cuotas vencidas sin pagar se suman al mes '
            'actual.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/debts/debt_history.dart';
import '../../../domain/debts/debt_overview.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan.dart';
import '../../../shared/widgets/entity_avatar.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import 'debt_detail_page.dart';

/// Qué parte del desglose se ve.
enum DebtsView {
  debt('Debo'),
  receivable('Me deben');

  const DebtsView(this.label);

  final String label;
}

/// El desglose de los totales "Deuda" y "Te deben" de Inicio (D105): de qué
/// tarjeta, préstamo o persona es cada parte, y con qué cuenta o persona
/// tiene que ver. Suma lo mismo que Inicio porque usa sus mismas reglas.
class DebtsPage extends ConsumerStatefulWidget {
  const DebtsPage({this.initial = DebtsView.debt, super.key});

  final DebtsView initial;

  @override
  ConsumerState<DebtsPage> createState() => _DebtsPageState();
}

class _DebtsPageState extends ConsumerState<DebtsPage> {
  late var _view = widget.initial;

  @override
  Widget build(BuildContext context) {
    final mainCurrency =
        ref.watch(profileProvider).value?.mainCurrencyCode ?? 'COP';
    final balances =
        ref.watch(accountBalancesProvider).value ?? const <AccountBalance>[];
    final cards = {
      for (final c in ref.watch(cardsProvider).value ?? const <CardSummary>[])
        c.account.id: c,
    };
    final loans = {
      for (final l in ref.watch(loansProvider).value ?? const <Loan>[]) l.id: l,
    };
    final debts = {
      for (final d in ref.watch(debtsProvider).value ?? const <Debt>[]) d.id: d,
    };
    final txs =
        ref.watch(transactionsProvider).value ?? const <TransactionView>[];
    final today = ref.today;
    // La moneda principal primero, como en Inicio.
    final overviews = DebtOverviewRules.of(balances)
      ..sort(
        (a, b) => a.currencyCode == mainCurrency
            ? -1
            : b.currencyCode == mainCurrency
            ? 1
            : a.currencyCode.compareTo(b.currencyCode),
      );
    final shown = [
      for (final o in overviews)
        if ((_view == DebtsView.debt ? o.debt : o.receivable).isNotEmpty) o,
    ];

    String? detail(Account account) => switch (account.kind) {
      AccountKind.creditCard => switch (cards[account.id]) {
        final c? when c.creditBalance.isPositive => 'Saldo a favor',
        final c? when c.suggestedPayment(today).isZero =>
          'Nada que pagar en este corte',
        final c? =>
          'Pagar ${MoneyFormatter.format(c.suggestedPayment(today))} '
              'al ${DateLabels.short(c.nextDue(today), today: today)}',
        null => null,
      },
      AccountKind.bankLoan => switch (loans[account.id]) {
        final l? => [
          if (l.next case final next?)
            '${next.number <= l.installmentCount ? 'Cuota ${next.number} de ${l.installmentCount}' : 'Lo que falta'} · '
                '${l.isOverdue(today) ? 'venció' : 'vence'} '
                '${DateLabels.short(next.dueDate, today: today)}',
          if (_disbursedTo(l, txs) case final name?) 'Entró a $name',
        ].join('\n'),
        null => null,
      },
      _ => switch (debts[account.id]) {
        final d? => [
          d.person.name,
          ?debtOriginLabel(d, DebtHistoryRules.of(d, txs), today),
        ].join('\n'),
        null => null,
      },
    };

    void open(Account account) => unawaited(
      context.push(switch (account.kind) {
        AccountKind.creditCard => Routes.card(account.id),
        AccountKind.bankLoan => Routes.loan(account.id),
        _ => Routes.debt(account.id),
      }),
    );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Deudas')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          SegmentedButton<DebtsView>(
            key: const Key('debts-view'),
            showSelectedIcon: false,
            segments: [
              for (final v in DebtsView.values)
                ButtonSegment(value: v, label: Text(v.label)),
            ],
            selected: {_view},
            onSelectionChanged: (s) => setState(() => _view = s.first),
          ),
          const SizedBox(height: 16),
          if (shown.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 24),
              child: Text(
                _view == DebtsView.debt
                    ? 'No debes nada: ni tarjetas, ni préstamos, ni personas.'
                    : 'Nadie te debe dinero.',
                key: const Key('debts-empty'),
                textAlign: TextAlign.center,
              ),
            ),
          for (final o in shown) ...[
            _Summary(
              overview: o,
              view: _view,
              showCurrency: overviews.length > 1,
            ),
            for (final g
                in _view == DebtsView.debt ? o.debt : o.receivable) ...[
              const SizedBox(height: 24),
              _GroupHeader(group: g),
              const SizedBox(height: 8),
              Card(
                child: Column(
                  children: withDividers([
                    for (final i in g.items)
                      ListTile(
                        key: Key('debts-item-${i.account.id}'),
                        isThreeLine: (detail(i.account) ?? '').contains('\n'),
                        leading: EntityAvatar(
                          kind: i.account.kind,
                          look: i.account.look,
                          color: i.account.color,
                        ),
                        title: Text(
                          i.account.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: switch ([
                          ?detail(i.account),
                          if (i.account.isArchived) 'Archivada',
                        ]) {
                          final lines when lines.isNotEmpty => Text(
                            lines.join('\n'),
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                          _ => null,
                        },
                        trailing: MoneyText(
                          i.amount,
                          tone: _view == DebtsView.debt
                              ? MoneyTone.debt
                              : MoneyTone.neutral,
                        ),
                        onTap: () => open(i.account),
                      ),
                  ], indent: RowDivider.avatarIndent),
                ),
              ),
            ],
            const SizedBox(height: 32),
          ],
        ],
      ),
    );
  }

  /// La cuenta a la que entró el dinero del préstamo, si se registró.
  static String? _disbursedTo(Loan loan, List<TransactionView> txs) {
    final id = loan.disbursementId;
    if (id == null) return null;
    final tx = txs.where((t) => t.id == id).firstOrNull;
    return tx?.lines
        .where((l) => l.accountId != loan.id)
        .firstOrNull
        ?.accountName;
  }
}

/// El total (el mismo de Inicio) y cuánto pesa cada grupo en él.
class _Summary extends StatelessWidget {
  const _Summary({
    required this.overview,
    required this.view,
    required this.showCurrency,
  });

  final DebtOverview overview;
  final DebtsView view;
  final bool showCurrency;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceColors.of(context);
    final on = colors.onHero;
    final text = Theme.of(context).textTheme
        .apply(bodyColor: on, displayColor: on);
    final soft = on.withValues(alpha: 0.8);
    final debt = view == DebtsView.debt;
    final groups = debt ? overview.debt : overview.receivable;
    final total = debt ? overview.debtTotal : overview.receivableTotal;
    return DecoratedBox(
      key: Key('debts-summary-${overview.currencyCode}'),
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
              [
                debt ? 'Deuda total' : 'Te deben en total',
                if (showCurrency) overview.currencyCode,
              ].join(' · '),
              style: text.titleSmall?.copyWith(color: soft),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(
                total,
                key: Key('debts-total-${overview.currencyCode}'),
                style: text.displaySmall?.copyWith(fontWeight: FontWeight.w700),
              ),
            ),
            if (groups.length > 1) ...[
              const SizedBox(height: 16),
              for (final g in groups) ...[
                _Share(group: g, total: total, on: on, soft: soft),
                const SizedBox(height: 8),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Un grupo dentro del total: su nombre, su importe y una barra con su parte.
class _Share extends StatelessWidget {
  const _Share({
    required this.group,
    required this.total,
    required this.on,
    required this.soft,
  });

  final DebtGroup group;
  final Money total;
  final Color on;
  final Color soft;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final part = total.isZero ? 0.0 : group.total.minor / total.minor;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                group.source.label,
                style: text.bodyMedium?.copyWith(color: soft),
              ),
            ),
            Text(
              MoneyFormatter.format(group.total),
              style: text.bodyMedium?.copyWith(
                color: on,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(AppRadii.pill),
          child: LinearProgressIndicator(
            value: part.clamp(0, 1),
            minHeight: 6,
            color: on,
            backgroundColor: on.withValues(alpha: 0.25),
            semanticsLabel:
                '${group.source.label}: ${(part * 100).round()} % del total',
          ),
        ),
      ],
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader({required this.group});

  final DebtGroup group;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        children: [
          Icon(switch (group.source) {
            DebtSource.cards => Icons.credit_card,
            DebtSource.loans => Icons.request_quote_outlined,
            DebtSource.people => Icons.handshake_outlined,
          }, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(group.source.label, style: text.titleMedium)),
          Text(MoneyFormatter.format(group.total), style: text.titleSmall),
        ],
      ),
    );
  }
}

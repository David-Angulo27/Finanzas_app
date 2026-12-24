import 'dart:async';

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/look_palette.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/accounts/account_flow.dart';
import '../../../domain/accounts/card_pocket.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../domain/accounts/payment_key.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/reconciliation/reconciliation.dart';
import '../../../domain/recurring/recurring.dart';
import '../../../shared/widgets/credit_card_face.dart';
import '../../../shared/widgets/entity_avatar.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../../shared/widgets/pressable.dart';
import '../../reconciliation/presentation/reconcile_sheet.dart';
import '../../recurring/presentation/recurring_page.dart';
import '../../transactions/presentation/transaction_editor.dart';
import '../../transactions/presentation/transaction_tile.dart';
import 'account_editor.dart';
import 'debit_card_editor.dart';
import 'pocket_sheet.dart';

/// Pantalla de una cuenta de dinero: banco, billetera, ahorro o efectivo
/// (D90). Su saldo, lo que entró y salió este mes, sus tarjetas débito y sus
/// movimientos. Las tarjetas de crédito y los préstamos tienen la suya. Solo
/// muestra: las cifras salen de `AccountFlowRules`.
class AccountDetailPage extends ConsumerStatefulWidget {
  const AccountDetailPage({required this.accountId, super.key});

  final String accountId;

  /// Las que abren esta pantalla al tocarlas en Cuentas.
  static bool opens(Account account) =>
      account.kind != AccountKind.creditCard && !account.kind.isInternal;

  @override
  ConsumerState<AccountDetailPage> createState() => _AccountDetailPageState();
}

class _AccountDetailPageState extends ConsumerState<AccountDetailPage> {
  static const _page = 40;

  var _filter = AccountMovementFilter.all;

  /// La tarjeta débito cuyos movimientos se muestran; `null`, todos.
  String? _cardId;
  var _shown = _page;

  @override
  Widget build(BuildContext context) {
    final balances = ref.watch(accountBalancesProvider);
    final balance = balances.value
        ?.where((b) => b.account.id == widget.accountId)
        .firstOrNull;
    if (balance == null || !AccountDetailPage.opens(balance.account)) {
      return Scaffold(
        appBar: const GlassAppBar(),
        body: Center(
          child: balances.isLoading
              ? const CircularProgressIndicator()
              : const Text('La cuenta no existe.'),
        ),
      );
    }

    final account = balance.account;
    final archived = account.isArchived;
    final today = ref.today;
    final txs = ref.watch(transactionsProvider).value ?? const [];
    final flow = AccountFlowRules.monthOf(
      txs,
      accountId: account.id,
      currencyCode: account.currencyCode,
      month: YearMonth.of(today),
    );
    final reconciled = lastReconciliationLabel(
      ref.watch(reconciliationsProvider).value ?? const [],
      account.id,
      today,
    );
    final cards = (ref.watch(debitCardsProvider).value ?? const [])
        .where((c) => c.accountId == account.id)
        .toList();
    // Una tarjeta que ya no existe no deja la lista vacía.
    final cardId = cards.any((c) => c.id == _cardId) ? _cardId : null;
    // El reparto solo se calcula si alguna tarjeta se maneja aparte (D104).
    final split = cards.any((c) => c.isSeparate)
        ? ref.watch(pocketSplitProvider(account.id)).value
        : null;
    // Lo que se paga solo desde esta cuenta (D104): gastos y
    // transferencias que salen de ella, sin los terminados.
    final recurring = [
      for (final r
          in ref.watch(recurringRulesProvider).value ?? const <RecurringRule>[])
        if (r.accountId == account.id &&
            r.type != TransactionType.income &&
            !r.isFinished)
          r,
    ];
    final movements = [
      for (final t in txs)
        if (AccountFlowRules.matches(t, account.id, _filter) &&
            (cardId == null || t.debitCardId == cardId))
          t,
    ];

    void register(TransactionType type) => unawaited(
      showTransactionEditor(
        context,
        initialType: type,
        initialAccountId: account.id,
      ),
    );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: Text(account.name),
        actions: [
          if (!archived && ReconciliationRules.canReconcile(account))
            IconButton(
              key: const Key('account-reconcile'),
              tooltip: 'Conciliar con el extracto',
              icon: const Icon(Icons.fact_check_outlined),
              onPressed: () => unawaited(showReconcileSheet(context, account)),
            ),
          IconButton(
            key: const Key('account-edit'),
            tooltip: 'Editar cuenta',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () =>
                unawaited(showAccountEditor(context, existing: balance)),
          ),
        ],
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          _Hero(
            balance: balance,
            flow: flow,
            reconciled: reconciled,
            split: split,
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
            child: Text(
              'De eso, ingresos ${MoneyFormatter.format(flow.income)} · '
              'gastos ${MoneyFormatter.format(flow.spending)}',
              key: const Key('account-breakdown'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 24),
          if (archived)
            const Card(
              child: ListTile(
                leading: Icon(Icons.archive_outlined),
                title: Text('Cuenta archivada'),
                subtitle: Text(
                  'Su saldo sigue contando. Reactívala desde "Editar" para '
                  'volver a usarla.',
                ),
              ),
            )
          else
            Row(
              children: [
                _Action(
                  key: const Key('account-add-expense'),
                  icon: Icons.north_east,
                  label: 'Gasto',
                  onTap: () => register(TransactionType.expense),
                ),
                _Action(
                  key: const Key('account-add-income'),
                  icon: Icons.add,
                  label: 'Ingreso',
                  onTap: () => register(TransactionType.income),
                ),
                _Action(
                  key: const Key('account-add-transfer'),
                  icon: Icons.swap_horiz,
                  label: 'Transferir',
                  onTap: () => register(TransactionType.transfer),
                ),
              ],
            ),
          if (account.paymentKey case final key?) ...[
            const SizedBox(height: 24),
            _PaymentKeyCard(key: const Key('account-payment-key'), value: key),
          ],
          if (account.kind.supportsDebitCards &&
              (cards.isNotEmpty || !archived)) ...[
            const SizedBox(height: 32),
            _DebitCards(
              account: account,
              cards: cards,
              selected: cardId,
              canAdd: !archived,
              split: split,
              onSelect: (id) => setState(() {
                _cardId = id == cardId ? null : id;
                _shown = _page;
              }),
            ),
          ],
          if (recurring.isNotEmpty) ...[
            const SizedBox(height: 32),
            _RecurringPayments(rules: recurring, cards: cards, today: today),
          ],
          const SizedBox(height: 32),
          // Con una tarjeta elegida, el título dice de cuál son, para no
          // confundirlos con todos los de la cuenta.
          if (cards.where((c) => c.id == cardId).firstOrNull case final card?)
            Row(
              children: [
                Expanded(
                  child: _Header(
                    'Movimientos de ${card.label}',
                    key: const Key('account-movements-title'),
                  ),
                ),
                TextButton(
                  key: const Key('account-clear-card'),
                  onPressed: () => setState(() {
                    _cardId = null;
                    _shown = _page;
                  }),
                  child: const Text('Ver todos'),
                ),
              ],
            )
          else
            const _Header('Movimientos', key: Key('account-movements-title')),
          const SizedBox(height: 8),
          SegmentedButton<AccountMovementFilter>(
            key: const Key('account-filter'),
            showSelectedIcon: false,
            segments: [
              for (final f in AccountMovementFilter.values)
                ButtonSegment(value: f, label: Text(f.label)),
            ],
            selected: {_filter},
            onSelectionChanged: (s) => setState(() {
              _filter = s.first;
              _shown = _page;
            }),
          ),
          const SizedBox(height: 16),
          if (movements.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 16),
              child: Text(
                txs.any(
                      (t) => AccountFlowRules.movementOf(t, account.id) != null,
                    )
                    ? 'No hay movimientos con este filtro.'
                    : 'Aún no hay movimientos en esta cuenta.',
                textAlign: TextAlign.center,
              ),
            )
          else
            ..._months(context, movements.take(_shown).toList()),
          if (movements.length > _shown)
            Center(
              child: TextButton(
                key: const Key('account-more'),
                onPressed: () => setState(() => _shown += _page),
                child: const Text('Ver más'),
              ),
            ),
        ],
      ),
    );
  }

  /// Los movimientos (del más reciente al más antiguo) agrupados por mes.
  List<Widget> _months(BuildContext context, List<TransactionView> txs) {
    final groups = <YearMonth, List<TransactionView>>{};
    for (final t in txs) {
      groups.putIfAbsent(YearMonth.of(t.date), () => []).add(t);
    }
    return [
      for (final MapEntry(key: month, value: items) in groups.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
          child: Text(
            DateLabels.monthYear(month),
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Card(
          child: Column(
            children: withDividers([
              for (final tx in items)
                TransactionTile(
                  tx: tx,
                  movement: AccountFlowRules.movementOf(tx, widget.accountId),
                  onTap: () =>
                      unawaited(showTransactionEditor(context, existing: tx)),
                ),
            ], indent: RowDivider.avatarIndent),
          ),
        ),
        const SizedBox(height: 16),
      ],
    ];
  }
}

/// El saldo sobre el color de la cuenta, con lo que entró y salió este mes.
class _Hero extends StatelessWidget {
  const _Hero({
    required this.balance,
    required this.flow,
    required this.reconciled,
    this.split,
  });

  final AccountBalance balance;
  final AccountMonthFlow flow;
  final String? reconciled;

  /// Con tarjetas manejadas aparte: lo disponible y lo de sus bolsillos.
  final PocketSplit? split;

  @override
  Widget build(BuildContext context) {
    final account = balance.account;
    final style = LookPalette.of(account.color);
    final text = Theme.of(context).textTheme
        .apply(bodyColor: style.on, displayColor: style.on);
    final subtitle = [
      account.kind.label,
      // Sin repetir el nombre: "Nequi" de Nequi.
      if (account.institution != account.name) ?account.institution,
      account.currencyCode,
    ].join(' · ');
    return DecoratedBox(
      key: const Key('account-hero'),
      decoration: lookDecoration(
        context,
        account.color,
        radius: BorderRadius.circular(AppRadii.sheet),
      ),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                EntityAvatar(
                  kind: account.kind,
                  look: account.look,
                  color: account.color,
                  ring: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        account.name,
                        style: text.titleMedium,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      Text(
                        subtitle,
                        style: text.bodySmall?.copyWith(color: style.soft),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            Text('Saldo', style: text.labelLarge?.copyWith(color: style.soft)),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(
                balance.balance,
                key: const Key('account-balance'),
                style: text.displaySmall?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (split case final split? when split.hasPockets) ...[
              const SizedBox(height: 4),
              Text(
                'Disponible ${MoneyFormatter.format(split.available)} · '
                'en tarjetas ${MoneyFormatter.format(split.pockets.values.fold(Money.zero(split.available.currencyCode), (a, b) => a + b))}',
                key: const Key('account-available'),
                style: text.bodyMedium?.copyWith(color: style.soft),
              ),
            ],
            if (reconciled case final reconciled?) ...[
              const SizedBox(height: 4),
              Text(
                reconciled,
                style: text.bodySmall?.copyWith(color: style.soft),
              ),
            ],
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: _Flow(
                    key: const Key('account-inflow'),
                    icon: Icons.south_west,
                    label: 'Entró este mes',
                    amount: flow.inflow,
                    style: style,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: _Flow(
                    key: const Key('account-outflow'),
                    icon: Icons.north_east,
                    label: 'Salió este mes',
                    amount: flow.outflow,
                    style: style,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Una cifra del mes sobre el color de la cuenta: con la flecha, sin verde
/// ni rojo, que no se leerían bien sobre todos los colores.
class _Flow extends StatelessWidget {
  const _Flow({
    required this.icon,
    required this.label,
    required this.amount,
    required this.style,
    super.key,
  });

  final IconData icon;
  final String label;
  final Money amount;
  final LookStyle style;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: style.on.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(AppRadii.field),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: style.on),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    style: text.labelMedium?.copyWith(color: style.soft),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: MoneyText(
                amount,
                style: text.titleMedium?.copyWith(
                  color: style.on,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Las tarjetas débito de la cuenta, con su color. Tocar una muestra solo sus
/// movimientos; mantenerla presionada, la edita.
class _DebitCards extends StatelessWidget {
  const _DebitCards({
    required this.account,
    required this.cards,
    required this.selected,
    required this.canAdd,
    required this.onSelect,
    this.split,
  });

  final Account account;
  final List<DebitCard> cards;
  final String? selected;
  final bool canAdd;
  final ValueChanged<String> onSelect;

  /// El bolsillo de las tarjetas manejadas aparte (D104).
  final PocketSplit? split;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    Widget face(DebitCard card) {
      final on = selected == card.id;
      // Un nodo propio: sin esto TalkBack lee el título de la sección junto
      // con la tarjeta.
      final pocket = card.isSeparate ? split?.pocketOf(card.id) : null;
      final faceWidget = Semantics(
        container: true,
        selected: on,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 200),
          opacity: selected == null || on ? 1 : 0.5,
          child: CreditCardFace(
            key: Key('debit-card-${card.id}'),
            name: card.label,
            kindLabel: card.isArchived
                ? 'Débito · archivada'
                : card.isSeparate
                ? 'Débito · aparte'
                : 'Débito',
            look: account.look,
            color: account.color,
            amount: pocket == null
                ? null
                : MoneyText(pocket, key: Key('pocket-${card.id}')),
            detail: on
                ? 'Mostrando sus movimientos'
                : 'Toca para ver sus movimientos',
            onTap: () => onSelect(card.id),
            onLongPress: () =>
                unawaited(showDebitCardEditor(context, existing: card)),
          ),
        ),
      );
      if (!card.isSeparate || account.isArchived) return faceWidget;
      void move({required bool toCard}) => unawaited(
        showPocketSheet(
          context,
          card: card,
          currencyCode: account.currencyCode,
          toCard: toCard,
        ),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          faceWidget,
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  key: Key('pocket-in-${card.id}'),
                  onPressed: () => move(toCard: true),
                  icon: const Icon(Icons.south_east, size: 18),
                  label: const Text('Pasar'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  key: Key('pocket-out-${card.id}'),
                  onPressed: () => move(toCard: false),
                  icon: const Icon(Icons.north_west, size: 18),
                  label: const Text('Devolver'),
                ),
              ),
            ],
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Expanded(child: _Header('Tarjetas débito')),
            if (canAdd)
              TextButton.icon(
                key: const Key('account-add-debit'),
                onPressed: () => unawaited(
                  showDebitCardEditor(context, accountId: account.id),
                ),
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Agregar'),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (cards.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              'Agrega la tarjeta débito de esta cuenta para saber con cuál '
              'pagaste cada gasto.',
            ),
          )
        else if (cards.length == 1)
          face(cards.single)
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            child: Row(
              children: [
                for (final (i, card) in cards.indexed) ...[
                  if (i > 0) const SizedBox(width: 12),
                  SizedBox(width: width * 0.78, child: face(card)),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

/// Los recurrentes que se pagan desde la cuenta (D104): primero los que se
/// cobran a la cuenta y luego los de cada tarjeta débito. Tocar uno lo edita.
class _RecurringPayments extends StatelessWidget {
  const _RecurringPayments({
    required this.rules,
    required this.cards,
    required this.today,
  });

  final List<RecurringRule> rules;
  final List<DebitCard> cards;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final groups = <String?, List<RecurringRule>>{};
    for (final r in rules) {
      groups.putIfAbsent(r.debitCardId, () => []).add(r);
    }
    final order = [
      if (groups.containsKey(null)) null,
      for (final c in cards)
        if (groups.containsKey(c.id)) c.id,
      // Una tarjeta que ya no está en la lista: sus recurrentes no se pierden.
      for (final id in groups.keys)
        if (id != null && !cards.any((c) => c.id == id)) id,
    ];
    String title(String? cardId) => switch (cardId) {
      null => 'De la cuenta',
      final id =>
        cards.where((c) => c.id == id).firstOrNull?.label ??
            groups[id]!.first.debitCardLabel ??
            'Tarjeta débito',
    };
    return Column(
      key: const Key('account-recurring'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Header('Pagos recurrentes'),
        for (final id in order) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
            child: Row(
              children: [
                Icon(
                  id == null ? Icons.account_balance_outlined : Icons.payment,
                  size: 16,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    id == null ? 'De la cuenta' : 'Débito · ${title(id)}',
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Card(
            child: Column(
              children: withDividers([
                for (final r in groups[id]!)
                  ListTile(
                    key: Key('account-recurring-${r.id}'),
                    title: Text(
                      r.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      [
                        r.frequency.label,
                        if (r.isPaused)
                          'En pausa'
                        else
                          'Próximo ${DateLabels.short(r.nextDate, today: today)}',
                        if (r.type == TransactionType.transfer)
                          'a ${r.toAccountName}',
                      ].join(' · '),
                    ),
                    trailing: MoneyText(
                      -r.amount,
                      tone: r.type == TransactionType.transfer
                          ? MoneyTone.neutral
                          : MoneyTone.signed,
                    ),
                    onTap: () => unawaited(
                      showRecurringEditor(
                        context,
                        existing: r,
                        savings: r.isSavings,
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ],
      ],
    );
  }
}

/// Acceso para registrar con esta cuenta ya elegida, como los del inicio.
class _Action extends StatelessWidget {
  const _Action({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Pressable(
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.field),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Container(
                  width: 60,
                  height: 52,
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.field),
                  ),
                  child: Icon(icon, color: scheme.onSecondaryContainer),
                ),
                const SizedBox(height: 8),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 8),
    child: Text(text, style: Theme.of(context).textTheme.titleMedium),
  );
}

/// La llave Bre-B de la cuenta (D96): a medias hasta que se pide verla, y con
/// un botón para copiarla y pegarla donde la pidan.
class _PaymentKeyCard extends StatefulWidget {
  const _PaymentKeyCard({required this.value, super.key});

  final PaymentKey value;

  @override
  State<_PaymentKeyCard> createState() => _PaymentKeyCardState();
}

class _PaymentKeyCardState extends State<_PaymentKeyCard> {
  bool _shown = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.value.value));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(content: Text('Llave copiada')));
  }

  @override
  Widget build(BuildContext context) {
    final key = widget.value;
    // La alfanumérica ya se ve entera: no hay nada que ocultar.
    final hides = key.masked != key.value;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.call_received),
        title: Text('Llave Bre-B · ${key.type.label}'),
        subtitle: Text(
          _shown ? key.value : key.masked,
          key: const Key('account-payment-key-value'),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (hides)
              IconButton(
                key: const Key('account-payment-key-show'),
                tooltip: _shown ? 'Ocultar la llave' : 'Ver la llave',
                icon: Icon(
                  _shown
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                ),
                onPressed: () => setState(() => _shown = !_shown),
              ),
            IconButton(
              key: const Key('account-payment-key-copy'),
              tooltip: 'Copiar la llave',
              icon: const Icon(Icons.copy_outlined),
              onPressed: () => unawaited(_copy()),
            ),
          ],
        ),
      ),
    );
  }
}

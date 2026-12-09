import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/sheet_form.dart';

/// Registra un pago de tarjeta y marca las cuotas que cubre.
Future<void> showCardPaymentSheet(
  BuildContext context,
  CardSummary card,
) async {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CardPaymentSheet(card: card),
  );
  if (result != null) {
    messenger.showSnackBar(
      SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
    );
  }
}

/// Cuota pendiente con el nombre de su compra, para elegirla al pagar.
typedef _Pending = ({InstallmentView installment, InstallmentPlanView plan});

class CardPaymentSheet extends ConsumerStatefulWidget {
  const CardPaymentSheet({required this.card, super.key});

  final CardSummary card;

  @override
  ConsumerState<CardPaymentSheet> createState() => _CardPaymentSheetState();
}

class _CardPaymentSheetState extends ConsumerState<CardPaymentSheet> {
  final _amount = TextEditingController();
  late LocalDate _date = ref.today;
  String? _fromAccountId;
  Set<String>? _selected; // null = aún no se calculó la selección inicial
  String? _error;
  bool _saving = false;

  CardSummary get _card => widget.card;
  Currency get _currency => Currencies.byCode(_card.account.currencyCode);

  @override
  void initState() {
    super.initState();
    final suggested = _card.suggestedPayment(ref.today);
    if (suggested.isPositive) {
      _amount.text = MoneyFormatter.format(suggested, withSymbol: false);
    }
    // Por defecto, la cuenta con la que se pagó la última vez.
    final options = _sources();
    final last = (ref.read(transactionsProvider).value ?? const [])
        .where((t) => t.type == TransactionType.cardPayment)
        .map((t) => t.source?.accountId)
        .firstOrNull;
    _fromAccountId = options.any((a) => a.id == last)
        ? last
        : options.firstOrNull?.id;
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  List<Account> _sources() => [
    for (final b
        in ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
      if (b.account.group == AccountGroup.available &&
          !b.account.isArchived &&
          b.account.currencyCode == _card.account.currencyCode)
        b.account,
  ];

  List<_Pending> _pending(List<InstallmentPlanView> plans) => [
    for (final p in plans)
      for (final i in p.installments)
        if (!i.isPaid) (installment: i, plan: p),
  ]..sort((a, b) => a.installment.dueDate.compareTo(b.installment.dueDate));

  void _setAmount(Money m) => setState(
    () => _amount.text = MoneyFormatter.format(m, withSymbol: false),
  );

  Future<void> _save() async {
    final amount = MoneyFormatter.tryParse(_amount.text, _currency);
    if (amount == null || !amount.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    if (_fromAccountId == null) {
      setState(() => _error = 'Selecciona la cuenta con la que pagas.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(cardRepositoryProvider)
          .recordPayment(
            CardPaymentDraft(
              date: _date,
              amount: amount,
              fromAccountId: _fromAccountId!,
              cardId: _card.account.id,
            ),
            installmentIds: _selected ?? const {},
          );
      if (mounted) {
        Navigator.of(context)
            .pop('Pago registrado: ${MoneyFormatter.format(amount)}');
      }
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.today;
    ref.watch(accountBalancesProvider);
    final sources = _sources();
    final plansAsync = ref.watch(installmentPlansProvider(_card.account.id));
    final pending = _pending(plansAsync.value ?? const <InstallmentPlanView>[]);
    final nextDue = _card.nextDue(today);
    // Selección inicial (una sola vez, al cargar): las cuotas que vencen
    // hasta el próximo pago.
    if (plansAsync.hasValue) {
      _selected ??= {
        for (final p in pending)
          if (!p.installment.dueDate.isAfter(nextDue)) p.installment.id,
      };
    }
    final selected = _selected ?? const <String>{};
    final suggested = _card.suggestedPayment(today);
    final amount = MoneyFormatter.tryParse(_amount.text, _currency);
    final paysMoreThanDebt = amount != null && amount > _card.debt;

    return SheetForm(
      error: _error,
      footer: FilledButton(
        onPressed: _saving ? null : () => unawaited(_save()),
        child: const Text('Registrar pago'),
      ),
      children: [
        Text('Pagar ${_card.account.name}', style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          'Un pago no es un gasto: baja tu cuenta y baja la deuda. Las compras '
          'ya se contaron como gasto cuando las hiciste.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('payment-amount'),
          controller: _amount,
          autofocus: suggested.isZero,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            MoneyInputFormatter(maxDecimals: _currency.minorUnits),
          ],
          style: theme.textTheme.headlineMedium,
          decoration: InputDecoration(
            labelText: 'Valor del pago',
            prefixText: '${_currency.symbol} ',
            hintText: '0',
            helperText: paysMoreThanDebt
                ? 'Es más que la deuda: la diferencia quedará como saldo a '
                      'favor en la tarjeta.'
                : null,
            helperMaxLines: 2,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            if (suggested.isPositive)
              ActionChip(
                label: Text('Sugerido ${MoneyFormatter.format(suggested)}'),
                onPressed: () => _setAmount(suggested),
              ),
            if (_card.debt.isPositive && _card.debt != suggested)
              ActionChip(
                label: Text(
                  'Toda la deuda ${MoneyFormatter.format(_card.debt)}',
                ),
                onPressed: () => _setAmount(_card.debt),
              ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          borderRadius: BorderRadius.circular(AppRadii.field),
          isExpanded: true,
          initialValue: sources.any((a) => a.id == _fromAccountId)
              ? _fromAccountId
              : null,
          decoration: const InputDecoration(labelText: 'Pagado desde'),
          hint: sources.isEmpty
              ? Text('No hay cuentas en ${_card.account.currencyCode}')
              : null,
          items: [
            for (final a in sources)
              DropdownMenuItem(
                value: a.id,
                child: Text(a.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) => setState(() => _fromAccountId = id),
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
        if (pending.isNotEmpty) ...[
          const SizedBox(height: 16),
          Text('Cuotas que cubre este pago', style: theme.textTheme.labelLarge),
          Text(
            'Marcadas: las que vencen hasta el ${DateLabels.numeric(nextDue)}. '
            'Si eliminas el pago, vuelven a quedar pendientes.',
            style: theme.textTheme.bodySmall,
          ),
          for (final p in pending)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: selected.contains(p.installment.id),
              title: Text(
                '${p.plan.title} · cuota ${p.installment.number}/'
                '${p.plan.count}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: Text(
                'Vence ${DateLabels.short(p.installment.dueDate, today: today)}',
              ),
              secondary: MoneyText(p.installment.principal),
              onChanged: (v) => setState(() {
                final s = {...selected};
                v ?? false
                    ? s.add(p.installment.id)
                    : s.remove(p.installment.id);
                _selected = s;
              }),
            ),
        ],
      ],
    );
  }
}

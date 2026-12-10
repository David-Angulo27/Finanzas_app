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
import '../../../domain/accounts/account.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/errors.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/rates/conversion.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../rates/presentation/currency_fields.dart';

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
  final _exchange = ExchangeForm();
  final _interest = TextEditingController();
  late LocalDate _date = ref.today;
  String? _fromAccountId;
  Set<String>? _selected; // null = aún no se calculó la selección inicial

  /// Registrar los intereses de las cuotas como cargo.
  bool _withInterest = true;

  /// Se propone el estimado hasta que el usuario lo corrija.
  bool _interestEdited = false;
  String? _error;
  bool _saving = false;

  CardSummary get _card => widget.card;
  Currency get _currency => Currencies.byCode(_card.account.currencyCode);

  /// El pago se escribe en la moneda de la tarjeta; si la cuenta está en
  /// otra, se convierte.
  Conversion get _conversion => Conversion(
    main:
        _sources()
            .where((a) => a.id == _fromAccountId)
            .firstOrNull
            ?.currencyCode ??
        _currency.code,
    other: _currency.code,
    chosen: _exchange.currency ?? _currency.code,
  );

  Money? get _typed => MoneyFormatter.tryParse(
    _amount.text,
    Currencies.byCode(_conversion.currency),
  );

  Money get _interestDue =>
      _withInterest ? _card.interestDue(ref.today) : Money.zero(_currency.code);

  /// Capital y, si se registran, los intereses de este pago.
  Money get _suggested => _card.suggestedPayment(ref.today) + _interestDue;

  @override
  void initState() {
    super.initState();
    final suggested = _suggested;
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
    _exchange.dispose();
    _interest.dispose();
    super.dispose();
  }

  /// Cuentas con las que se puede pagar, primero las de la moneda de la
  /// tarjeta.
  List<Account> _sources() {
    final accounts = [
      for (final b
          in ref.read(accountBalancesProvider).value ??
              const <AccountBalance>[])
        if (b.account.group == AccountGroup.available && !b.account.isArchived)
          b.account,
    ];
    bool same(Account a) => a.currencyCode == _card.account.currencyCode;
    return [...accounts.where(same), ...accounts.where((a) => !same(a))];
  }

  List<_Pending> _pending(List<InstallmentPlanView> plans) => [
    for (final p in plans)
      for (final i in p.installments)
        if (!i.isPaid) (installment: i, plan: p),
  ]..sort((a, b) => a.installment.dueDate.compareTo(b.installment.dueDate));

  /// [m] en la moneda de la tarjeta.
  void _setAmount(Money m) => setState(() {
    _exchange.currency = m.currencyCode;
    _amount.text = MoneyFormatter.format(m, withSymbol: false);
  });

  /// Intereses estimados de las cuotas elegidas.
  Money _estimatedInterest(List<_Pending> pending, Set<String> selected) =>
      pending
          .where((p) => selected.contains(p.installment.id))
          .map((p) => p.installment.pendingInterest)
          .nonNulls
          .fold(Money.zero(_currency.code), (s, m) => s + m);

  void _toggleInterest(bool on) {
    final wasSuggested = _typed == _suggested;
    setState(() => _withInterest = on);
    if (wasSuggested) _setAmount(_suggested);
  }

  Future<void> _save(Money estimatedInterest) async {
    final typed = _typed;
    if (typed == null || !typed.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    if (_fromAccountId == null) {
      setState(() => _error = 'Selecciona la cuenta con la que pagas.');
      return;
    }
    Money? interest;
    if (estimatedInterest.isPositive && _withInterest) {
      interest = _interestEdited
          ? MoneyFormatter.tryParse(_interest.text, _currency)
          : estimatedInterest;
      if (interest == null || !interest.isPositive) {
        setState(
          () => _error =
              'Escribe los intereses que te cobraron, o no los registres.',
        );
        return;
      }
    }
    final Money amount;
    final CurrencyExchange? exchange;
    try {
      (:amount, :exchange) = _exchange.resolve(_conversion, typed);
    } on DomainException catch (e) {
      setState(() => _error = e.message);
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
              exchange: exchange,
              fromAccountId: _fromAccountId!,
              cardId: _card.account.id,
            ),
            installmentIds: _selected ?? const {},
            interest: interest,
          );
      if (mounted) {
        Navigator.of(context)
            .pop('Pago registrado: ${MoneyFormatter.format(typed)}');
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
    final suggested = _suggested;
    final conversion = _conversion;
    final estimatedInterest = _estimatedInterest(pending, selected);
    final showInterest = estimatedInterest.isPositive;
    if (showInterest && !_interestEdited) {
      final text = MoneyFormatter.format(estimatedInterest, withSymbol: false);
      if (_interest.text != text) _interest.text = text;
    }
    // Lo que llega a la tarjeta, en su moneda.
    final resolved = _exchange.tryResolve(conversion, _typed);
    final arrives = resolved == null
        ? null
        : resolved.amount.currencyCode == _currency.code
        ? resolved.amount
        : resolved.exchange?.original;
    final allDebt = _card.debt + _interestDue;
    final paysMoreThanDebt = arrives != null && arrives > allDebt;

    return SheetForm(
      error: _error,
      footer: FilledButton(
        onPressed: _saving ? null : () => unawaited(_save(estimatedInterest)),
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
        CurrencyAmountField(
          key: const Key('payment-amount'),
          controller: _amount,
          conversion: conversion,
          onCurrency: (code) => setState(() => _exchange.currency = code),
          autofocus: suggested.isZero,
          label: 'Valor del pago',
          helperText: paysMoreThanDebt
              ? 'Es más que la deuda: la diferencia quedará como saldo a '
                    'favor en la tarjeta.'
              : null,
          onChanged: (_) => setState(() {}),
        ),
        ExchangeSection(
          form: _exchange,
          conversion: conversion,
          amount: _amount,
          onChanged: () => setState(() {}),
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
            if (_card.debt.isPositive && allDebt != suggested)
              ActionChip(
                label: Text('Toda la deuda ${MoneyFormatter.format(allDebt)}'),
                onPressed: () => _setAmount(allDebt),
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
              ? const Text('No hay cuentas disponibles')
              : null,
          items: [
            for (final a in sources)
              DropdownMenuItem(
                value: a.id,
                child: Text(
                  a.currencyCode == _currency.code
                      ? a.name
                      : '${a.name} (${a.currencyCode})',
                  overflow: TextOverflow.ellipsis,
                ),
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
                [
                  'Vence '
                      '${DateLabels.short(p.installment.dueDate, today: today)}',
                  if (p.installment.pendingInterest case final interest?)
                    'interés ${MoneyFormatter.format(interest)}',
                ].join(' · '),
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
        if (showInterest) ...[
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('payment-interest'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Registrar los intereses'),
            subtitle: const Text(
              'Como un gasto aparte, en "Intereses y comisiones". Si ya los '
              'anotaste, apágalo.',
            ),
            value: _withInterest,
            onChanged: _toggleInterest,
          ),
          if (_withInterest)
            MoneyField(
              key: const Key('payment-interest-amount'),
              controller: _interest,
              currency: _currency,
              label: 'Intereses',
              helperText: 'Es un estimado: corrígelo con el de tu extracto.',
              onChanged: (_) => _interestEdited = true,
            ),
        ],
      ],
    );
  }
}

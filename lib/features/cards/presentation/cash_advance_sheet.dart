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
import '../../../domain/cards/card_cycle.dart';
import '../../../domain/cards/cash_advance.dart';
import '../../../domain/cards/installment_schedule.dart';
import '../../../domain/cards/installment_terms.dart';
import '../../../domain/errors.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/rates/conversion.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../rates/presentation/currency_fields.dart';
import '../../rates/presentation/terms_fields.dart';

/// Registra o edita un avance de la tarjeta (D100). [existing]: el avance a
/// editar (su comisión es su propio movimiento y se edita aparte).
Future<void> showCashAdvanceSheet(
  BuildContext context, {
  CardSummary? card,
  TransactionView? existing,
}) async {
  assert(card != null || existing != null);
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => CashAdvanceSheet(card: card, existing: existing),
  );
  if (result != null) {
    messenger.showSnackBar(
      SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
    );
  }
}

class CashAdvanceSheet extends ConsumerStatefulWidget {
  const CashAdvanceSheet({this.card, this.existing, super.key});

  final CardSummary? card;
  final TransactionView? existing;

  @override
  ConsumerState<CashAdvanceSheet> createState() => _CashAdvanceSheetState();
}

class _CashAdvanceSheetState extends ConsumerState<CashAdvanceSheet> {
  final _amount = TextEditingController();
  final _installments = TextEditingController(text: '12');
  final _fee = TextEditingController();
  final _description = TextEditingController();
  final _exchange = ExchangeForm();
  final _terms = TermsForm();
  late LocalDate _date = ref.today;
  String? _cardId;
  String? _toAccountId;
  AdvanceFeeMode _feeMode = AdvanceFeeMode.financed;
  String? _error;
  bool _saving = false;

  bool get _editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing?.toDraft() case final CashAdvanceDraft d) {
      _cardId = d.cardId;
      _toAccountId = d.toAccountId;
      _date = d.date;
      _amount.text = MoneyFormatter.format(d.amount, withSymbol: false);
      _installments.text = '${d.installments}';
      _description.text = d.description ?? '';
      _terms.load(d.terms ?? InstallmentTerms.zero);
      _exchange.show(
        _amount,
        d.amount,
        d.exchange,
        second: d.exchange?.original.currencyCode,
      );
    } else {
      _cardId = widget.card!.account.id;
      // Por defecto, la cuenta a la que llegó el último avance.
      final last = (ref.read(transactionsProvider).value ?? const [])
          .where((t) => t.type == TransactionType.cashAdvance)
          .map((t) => t.destination?.accountId)
          .firstOrNull;
      final options = _destinations();
      _toAccountId = options.any((a) => a.id == last)
          ? last
          : options.firstOrNull?.id;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _installments.dispose();
    _fee.dispose();
    _description.dispose();
    _exchange.dispose();
    _terms.dispose();
    super.dispose();
  }

  CardSummary? get _card => (ref.read(cardsProvider).value ?? const [])
      .where((c) => c.account.id == _cardId)
      .firstOrNull;

  Currency get _currency =>
      Currencies.byCode(_card?.account.currencyCode ?? 'COP');

  /// Cualquier cuenta de dinero disponible: primero las de la moneda de la
  /// tarjeta.
  List<Account> _destinations() {
    final code = _card?.account.currencyCode;
    final accounts = [
      for (final b
          in ref.read(accountBalancesProvider).value ??
              const <AccountBalance>[])
        if (b.account.group == AccountGroup.available &&
            (!b.account.isArchived || b.account.id == _toAccountId))
          b.account,
    ];
    bool same(Account a) => a.currencyCode == code;
    return [...accounts.where(same), ...accounts.where((a) => !same(a))];
  }

  /// El avance se escribe en la moneda de la tarjeta; si la cuenta está en
  /// otra, se pide la tasa (nunca se convierte sola).
  Conversion get _conversion => Conversion(
    main: _currency.code,
    other:
        _destinations()
            .where((a) => a.id == _toAccountId)
            .firstOrNull
            ?.currencyCode ??
        _currency.code,
    chosen: _exchange.currency ?? _currency.code,
  );

  Money? get _typed => MoneyFormatter.tryParse(
    _amount.text,
    Currencies.byCode(_conversion.currency),
  );

  int get _count => int.tryParse(_installments.text.trim()) ?? 0;

  Money? get _feeAmount {
    if (_fee.text.trim().isEmpty) return null;
    return MoneyFormatter.tryParse(_fee.text, _currency);
  }

  /// La simulación, si lo escrito alcanza para hacerla.
  CashAdvanceSimulation? _simulation() {
    final card = _card;
    final resolved = _exchange.tryResolve(_conversion, _typed);
    if (card == null || resolved == null) return null;
    if (_count < 1 || _count > InstallmentSchedule.maxInstallments) {
      return null;
    }
    InstallmentTerms? terms;
    try {
      terms = _terms.build();
    } on DomainException {
      terms = null;
    }
    try {
      return CashAdvanceSimulation.of(
        amount: resolved.amount,
        date: _date,
        installments: _count,
        cycle: CardCycle(
          statementDay: card.details.statementDay,
          dueDay: card.details.dueDay,
        ),
        terms: terms,
        fee: _editing ? null : _feeAmount,
      );
    } on DomainException {
      return null;
    }
  }

  Future<void> _save() async {
    final typed = _typed;
    if (typed == null || !typed.isPositive) {
      setState(() => _error = 'Escribe el valor del avance.');
      return;
    }
    if (_toAccountId == null) {
      setState(() => _error = 'Elige la cuenta a la que llegó el dinero.');
      return;
    }
    if (!_editing && _fee.text.trim().isNotEmpty && _feeAmount == null) {
      setState(() => _error = 'Escribe una comisión válida, o déjala vacía.');
      return;
    }
    final CashAdvanceDraft draft;
    try {
      final (:amount, :exchange) = _exchange.resolve(_conversion, typed);
      final text = _description.text.trim();
      draft = CashAdvanceDraft(
        date: _date,
        amount: amount,
        exchange: exchange,
        cardId: _cardId!,
        toAccountId: _toAccountId!,
        description: text.isEmpty ? null : text,
        installments: _count,
        terms: _terms.build(),
      );
    } on DomainException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (widget.existing case final existing?) {
        await ref.read(ledgerRepositoryProvider).update(existing.id, draft);
      } else {
        await ref
            .read(cardRepositoryProvider)
            .recordCashAdvance(
              CashAdvanceInput(
                advance: draft,
                fee: _feeAmount,
                feeMode: _feeMode,
              ),
            );
      }
      if (mounted) {
        Navigator.of(context).pop(
          _editing
              ? 'Avance actualizado'
              : 'Avance registrado: ${MoneyFormatter.format(typed)}',
        );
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

  Future<void> _delete() async {
    final existing = widget.existing!;
    final ok = await confirmAction(
      context,
      title: 'Eliminar el avance',
      message:
          'Se eliminan el avance, sus cuotas y su comisión. La deuda de la '
          'tarjeta y el saldo de la cuenta vuelven a como estaban.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(ledgerRepositoryProvider).delete(existing.id);
      if (mounted) Navigator.of(context).pop('Avance eliminado');
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.today;
    ref
      ..watch(accountBalancesProvider)
      ..watch(cardsProvider);
    final card = _card;
    final destinations = _destinations();
    final conversion = _conversion;
    final simulation = _simulation();
    final feeMode = _feeAmount == null ? null : _feeMode;

    return SheetForm(
      error: _error,
      footer: Row(
        children: [
          if (_editing) ...[
            IconButton(
              key: const Key('advance-delete'),
              tooltip: 'Eliminar el avance',
              onPressed: _saving ? null : () => unawaited(_delete()),
              icon: const Icon(Icons.delete_outline),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: FilledButton(
              key: const Key('advance-save'),
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(_editing ? 'Guardar cambios' : 'Registrar avance'),
            ),
          ),
        ],
      ),
      children: [
        Text(
          _editing ? 'Editar avance' : 'Avance de ${card?.account.name ?? ''}',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          'Es dinero que te presta el banco: llega a tu cuenta y sube la deuda '
          'de la tarjeta. No es un ingreso.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        CurrencyAmountField(
          key: const Key('advance-amount'),
          controller: _amount,
          conversion: conversion,
          onCurrency: (code) => setState(() => _exchange.currency = code),
          autofocus: !_editing,
          label: 'Valor del avance',
          onChanged: (_) => setState(() {}),
        ),
        ExchangeSection(
          form: _exchange,
          conversion: conversion,
          amount: _amount,
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          key: const Key('advance-destination'),
          borderRadius: BorderRadius.circular(AppRadii.field),
          isExpanded: true,
          initialValue: destinations.any((a) => a.id == _toAccountId)
              ? _toAccountId
              : null,
          decoration: const InputDecoration(labelText: 'Llega a'),
          hint: destinations.isEmpty
              ? const Text('No hay cuentas disponibles')
              : null,
          items: [
            for (final a in destinations)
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
          onChanged: (id) => setState(() => _toAccountId = id),
        ),
        const SizedBox(height: 12),
        DateChip(
          date: _date,
          today: today,
          onChanged: (d) => setState(() => _date = d),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('advance-installments'),
          controller: _installments,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Número de cuotas',
            helperText:
                'Cada mes, el día de pago de la tarjeta. Máximo '
                '${InstallmentSchedule.maxInstallments}.',
            helperMaxLines: 2,
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 16),
        InstallmentTermsFields(
          form: _terms,
          installments: [
            for (final r in simulation?.rows ?? const <AdvanceInstallmentRow>[])
              (number: r.number, dueDate: r.dueDate, principal: r.principal),
          ],
          onChanged: () => setState(() {}),
        ),
        if (!_editing) ...[
          const SizedBox(height: 16),
          MoneyField(
            key: const Key('advance-fee'),
            controller: _fee,
            currency: _currency,
            label: 'Comisión (opcional)',
            helperText: 'Lo que cobra el banco por hacer el avance.',
            onChanged: (_) => setState(() {}),
          ),
          if (feeMode != null) ...[
            const SizedBox(height: 8),
            SegmentedButton<AdvanceFeeMode>(
              key: const Key('advance-fee-mode'),
              segments: [
                for (final m in AdvanceFeeMode.values)
                  ButtonSegment(value: m, label: Text(m.label)),
              ],
              selected: {_feeMode},
              showSelectedIcon: false,
              onSelectionChanged: (s) => setState(() => _feeMode = s.first),
            ),
            const SizedBox(height: 4),
            Text(
              _feeMode == AdvanceFeeMode.financed
                  ? 'Se suma a la deuda de la tarjeta; a tu cuenta llega todo '
                        'el avance.'
                  : 'A tu cuenta llega el avance menos la comisión.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ] else
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              'La comisión, si la hubo, es su propio movimiento: se edita '
              'desde Movimientos.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 16),
        TextField(
          controller: _description,
          maxLength: 200,
          decoration: const InputDecoration(
            labelText: 'Descripción (opcional)',
            hintText: 'Para qué fue el avance',
          ),
        ),
        if (simulation != null) ...[
          const SizedBox(height: 8),
          _SimulationCard(simulation: simulation, today: today),
        ],
      ],
    );
  }
}

/// Lo que se terminará pagando, y cada cuota, antes de guardar.
class _SimulationCard extends StatelessWidget {
  const _SimulationCard({required this.simulation, required this.today});

  final CashAdvanceSimulation simulation;
  final LocalDate today;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = simulation;
    final first = s.rows.first;
    Widget line(String label, Money value, {bool strong = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
          MoneyText(
            value,
            style: strong
                ? theme.textTheme.titleSmall
                : theme.textTheme.bodyMedium,
          ),
        ],
      ),
    );
    return Card(
      key: const Key('advance-simulation'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Simulación', style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  'Estimada con la tasa que escribiste. El banco puede '
                  'redondear distinto: al pagar, registras lo que te '
                  'cobraron.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                line(
                  'Primera cuota (${first.number} de ${s.rows.length})',
                  first.total,
                ),
                line('Capital', s.principal),
                line('Intereses estimados', s.interest),
                if (s.fee case final fee?) line('Comisión', fee),
                const Divider(height: 16),
                line('Total que pagarás', s.totalPaid, strong: true),
              ],
            ),
          ),
          ExpansionTile(
            key: const Key('advance-installments-table'),
            shape: const Border(),
            title: Text('Ver las ${s.rows.length} cuotas'),
            children: [
              for (final r in s.rows)
                ListTile(
                  dense: true,
                  title: Text('Cuota ${r.number} de ${s.rows.length}'),
                  subtitle: Text(
                    [
                      DateLabels.numeric(r.dueDate),
                      'capital ${MoneyFormatter.format(r.principal)}',
                      if (r.interest.isPositive)
                        'interés ${MoneyFormatter.format(r.interest)}',
                    ].join(' · '),
                  ),
                  trailing: MoneyText(r.total),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

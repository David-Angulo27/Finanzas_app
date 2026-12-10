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
import '../../../domain/cards/card_cycle.dart';
import '../../../domain/institutions/account_look.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../institutions/look_controller.dart';
import '../../institutions/presentation/look_section.dart';

/// Crea o edita una tarjeta. Devuelve el id de la tarjeta creada.
Future<String?> showCardEditor(BuildContext context, {CardSummary? existing}) =>
    showSoftSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => CardEditor(existing: existing),
    );

class CardEditor extends ConsumerStatefulWidget {
  const CardEditor({this.existing, super.key});

  final CardSummary? existing;

  @override
  ConsumerState<CardEditor> createState() => _CardEditorState();
}

class _CardEditorState extends ConsumerState<CardEditor> {
  late final CardSummary? _card = widget.existing;
  late final _name = TextEditingController(text: _card?.account.name);
  late final _look = LookController(
    _name,
    LookDraft.from(
      _card?.account.look ?? const AccountLook(),
      institutionName: _card?.account.institution,
    ),
  );
  late final _digits = TextEditingController(text: _card?.account.lastDigits);
  late final _limit = TextEditingController(
    text: _card == null
        ? ''
        : MoneyFormatter.format(_card.details.creditLimit, withSymbol: false),
  );
  late final _debt = TextEditingController(
    text: _card == null || _card.account.openingBalance.isZero
        ? ''
        : MoneyFormatter.format(
            -_card.account.openingBalance,
            withSymbol: false,
          ),
  );
  late final _fee = TextEditingController(
    text: _card?.details.fee == null
        ? ''
        : MoneyFormatter.format(_card!.details.fee!.amount, withSymbol: false),
  );
  late String _currencyCode =
      _card?.account.currencyCode ??
      ref.read(profileProvider).value?.mainCurrencyCode ??
      Currencies.cop.code;
  late LocalDate _openingDate = _card?.account.openingDate ?? ref.today;
  late int _statementDay = _card?.details.statementDay ?? 30;
  late int _dueDay = _card?.details.dueDay ?? 15;
  late bool _hasFee = _card?.details.fee != null;
  late FeeFrequency _feeFrequency =
      _card?.details.fee?.frequency ?? FeeFrequency.monthly;
  LocalDate? _feeNextDate;
  String? _error;
  bool _saving = false;

  bool get _isEditing => _card != null;

  /// Por defecto, la cuota de manejo se cobra en el próximo corte.
  LocalDate get _effectiveFeeNext =>
      _feeNextDate ??
      _card?.details.fee?.nextChargeDate ??
      CardCycle(
        statementDay: _statementDay,
        dueDay: _dueDay,
      ).statementFor(ref.today);

  @override
  void dispose() {
    _look.dispose();
    _name.dispose();
    _limit.dispose();
    _digits.dispose();
    _debt.dispose();
    _fee.dispose();
    super.dispose();
  }

  Money? _parse(TextEditingController c, {bool optional = false}) {
    if (c.text.trim().isEmpty) {
      return optional ? Money.zero(_currencyCode) : null;
    }
    return MoneyFormatter.tryParse(c.text, Currencies.byCode(_currencyCode));
  }

  Future<void> _save() async {
    final limit = _parse(_limit);
    final debt = _parse(_debt, optional: true);
    final feeAmount = _hasFee ? _parse(_fee) : null;
    final problem = limit == null
        ? 'Escribe el cupo total de la tarjeta.'
        : debt == null
        ? 'La deuda al empezar no es un importe válido.'
        : _hasFee && feeAmount == null
        ? 'Escribe el valor de la cuota de manejo.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    _look.flush();
    final input = CardInput(
      name: _name.text,
      institution: _look.value.institutionName(),
      lastDigits: _digits.text,
      look: _look.value.toLook(_name.text, isCard: true),
      currencyCode: _currencyCode,
      creditLimit: limit!,
      currentDebt: debt!,
      openingDate: _openingDate,
      statementDay: _statementDay,
      dueDay: _dueDay,
      fee: _hasFee
          ? HandlingFee(
              amount: feeAmount!,
              frequency: _feeFrequency,
              nextChargeDate: _effectiveFeeNext,
            )
          : null,
    );
    await _run(() async {
      final repo = ref.read(cardRepositoryProvider);
      if (_isEditing) {
        await repo.update(_card!.account.id, input);
        return _card.account.id;
      }
      return repo.create(input);
    });
  }

  Future<void> _toggleArchive() async {
    final card = _card!;
    if (!card.account.isArchived) {
      final ok = await confirmAction(
        context,
        title: '¿Archivar "${card.account.name}"?',
        message: [
          'Se conserva todo su historial, pero no aparecerá para registrar '
              'compras nuevas ni se cobrará su cuota de manejo.',
          if (!card.debt.isZero)
            '\nAtención: todavía debes ${MoneyFormatter.format(card.debt)}. '
                'Esa deuda seguirá contando hasta que la pagues.',
        ].join('\n'),
        confirmLabel: 'Archivar',
      );
      if (!ok) return;
    }
    await _run(() async {
      await ref
          .read(accountRepositoryProvider)
          .setArchived(card.account.id, archived: !card.account.isArchived);
      return null;
    });
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await action();
      if (mounted) Navigator.of(context).pop(id);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  Future<LocalDate?> _pickDate(LocalDate initial, {String? help}) async {
    final picked = await showSoftDatePicker(
      context: context,
      initialDate: initial.toDateTime(),
      firstDate: DateTime(2000),
      lastDate: ref.today.addDays(400).toDateTime(),
      helpText: help,
    );
    return picked == null ? null : LocalDate.fromDateTime(picked);
  }

  Widget _moneyField(
    TextEditingController controller, {
    required String label,
    String? helper,
    Key? key,
  }) {
    final currency = Currencies.byCode(_currencyCode);
    return TextField(
      key: key,
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [MoneyInputFormatter(maxDecimals: currency.minorUnits)],
      decoration: InputDecoration(
        labelText: label,
        prefixText: '${currency.symbol} ',
        hintText: '0',
        helperText: helper,
        helperMaxLines: 3,
      ),
    );
  }

  Widget _dayField({
    required String label,
    required int value,
    required ValueChanged<int> onChanged,
  }) => DropdownButtonFormField<int>(
    borderRadius: BorderRadius.circular(AppRadii.field),
    isExpanded: true,
    initialValue: value,
    decoration: InputDecoration(labelText: label),
    items: [
      for (var d = 1; d <= 31; d++)
        DropdownMenuItem(value: d, child: Text('Día $d')),
    ],
    onChanged: (d) {
      if (d != null) setState(() => onChanged(d));
    },
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.today;

    return SheetForm(
      error: _error,
      footer: Row(
        children: [
          if (_isEditing) ...[
            IconButton.outlined(
              tooltip: _card!.account.isArchived ? 'Reactivar' : 'Archivar',
              onPressed: _saving ? null : () => unawaited(_toggleArchive()),
              icon: Icon(
                _card.account.isArchived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton(
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(_isEditing ? 'Guardar cambios' : 'Crear tarjeta'),
            ),
          ),
        ],
      ),
      children: [
        Text(
          _isEditing ? 'Editar tarjeta' : 'Nueva tarjeta de crédito',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('card-name'),
          controller: _name,
          autofocus: !_isEditing,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nombre',
            hintText: 'Visa Bancolombia, Mastercard…',
            helperText: 'Nunca se guarda el número de la tarjeta.',
          ),
        ),
        const SizedBox(height: 4),
        LookSection(controller: _look, kind: AccountKind.creditCard),
        const SizedBox(height: 4),
        LastDigitsField(_digits, key: const Key('card-digits')),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          borderRadius: BorderRadius.circular(AppRadii.field),
          isExpanded: true,
          initialValue: _currencyCode,
          decoration: const InputDecoration(labelText: 'Moneda'),
          items: [
            for (final c in Currencies.all)
              DropdownMenuItem(
                value: c.code,
                child: Text(
                  '${c.code} — ${c.name}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (c) {
            if (c != null) setState(() => _currencyCode = c);
          },
        ),
        const SizedBox(height: 12),
        _moneyField(_limit, label: 'Cupo total', key: const Key('card-limit')),
        const SizedBox(height: 12),
        _moneyField(
          _debt,
          key: const Key('card-debt'),
          label: 'Deuda al empezar (opcional)',
          helper:
              'Lo que debías en la tarjeta en la fecha de abajo. La deuda '
              'actual se calcula con las compras y los pagos.',
        ),
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: ActionChip(
            avatar: const Icon(Icons.calendar_today_outlined, size: 18),
            label: Text(
              'Deuda al ${DateLabels.short(_openingDate, today: today)}',
            ),
            onPressed: () => unawaited(() async {
              final d = await _pickDate(
                _openingDate,
                help: 'Fecha de la deuda',
              );
              if (d != null) setState(() => _openingDate = d);
            }()),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: _dayField(
                label: 'Día de corte',
                value: _statementDay,
                onChanged: (d) => _statementDay = d,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _dayField(
                label: 'Día límite de pago',
                value: _dueDay,
                onChanged: (d) => _dueDay = d,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Cuota de manejo'),
          subtitle: const Text('Se registra sola el día de corte'),
          value: _hasFee,
          onChanged: (v) => setState(() => _hasFee = v),
        ),
        if (_hasFee) ...[
          _moneyField(_fee, label: 'Valor de la cuota de manejo'),
          const SizedBox(height: 12),
          DropdownButtonFormField<FeeFrequency>(
            borderRadius: BorderRadius.circular(AppRadii.field),
            isExpanded: true,
            initialValue: _feeFrequency,
            decoration: const InputDecoration(labelText: 'Frecuencia'),
            items: [
              for (final f in FeeFrequency.values)
                DropdownMenuItem(value: f, child: Text(f.label)),
            ],
            onChanged: (f) {
              if (f != null) setState(() => _feeFrequency = f);
            },
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: ActionChip(
              avatar: const Icon(Icons.event_repeat_outlined, size: 18),
              label: Text(
                'Próximo cobro: ${DateLabels.short(_effectiveFeeNext, today: today)}',
              ),
              onPressed: () => unawaited(() async {
                final d = await _pickDate(
                  _effectiveFeeNext,
                  help: 'Próximo cobro de la cuota de manejo',
                );
                if (d != null) setState(() => _feeNextDate = d);
              }()),
            ),
          ),
        ],
      ],
    );
  }
}

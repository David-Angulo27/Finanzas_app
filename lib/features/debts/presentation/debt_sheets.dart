import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/exchange_rate.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/errors.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/rates/conversion.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../attachments/presentation/attachments_section.dart';
import '../../rates/presentation/currency_fields.dart';
import '../../transactions/presentation/transaction_actions.dart';

Future<String?> _sheet(BuildContext context, Widget child) async {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => child,
  );
  if (result != null) {
    messenger.showSnackBar(
      SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
    );
  }
  return result;
}

/// Cuentas de dinero disponible, primero las de [currencyCode] (más [keepId]
/// aunque esté archivada, para editar movimientos antiguos).
List<Account> _moneyAccounts(
  WidgetRef ref,
  String currencyCode, {
  String? keepId,
}) {
  final accounts = [
    for (final b
        in ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
      if (b.account.group == AccountGroup.available &&
          (!b.account.isArchived || b.account.id == keepId))
        b.account,
  ];
  return [
    ...accounts.where((a) => a.currencyCode == currencyCode),
    ...accounts.where((a) => a.currencyCode != currencyCode),
  ];
}

Account? _accountById(WidgetRef ref, String? id) =>
    (ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
        .map((b) => b.account)
        .where((a) => a.id == id)
        .firstOrNull;

/// Pide nombre (y nota) de una persona. Devuelve el id creado o editado.
Future<String?> showPersonDialog(
  BuildContext context,
  WidgetRef ref, {
  Person? existing,
}) => showSoftDialog<String>(
  context: context,
  builder: (_) => _PersonDialog(existing: existing),
);

class _PersonDialog extends ConsumerStatefulWidget {
  const _PersonDialog({this.existing});

  final Person? existing;

  @override
  ConsumerState<_PersonDialog> createState() => _PersonDialogState();
}

class _PersonDialogState extends ConsumerState<_PersonDialog> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late final _note = TextEditingController(text: widget.existing?.note);
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final repo = ref.read(debtRepositoryProvider);
    final input = PersonInput(name: _name.text, note: _note.text);
    try {
      final existing = widget.existing;
      final id = existing == null
          ? await repo.createPerson(input)
          : await repo
                .updatePerson(existing.id, input)
                .then((_) => existing.id);
      if (mounted) Navigator.of(context).pop(id);
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.existing == null ? 'Nueva persona' : 'Editar persona'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const Key('person-name'),
          controller: _name,
          autofocus: true,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(labelText: 'Nombre', errorText: _error),
          onSubmitted: (_) => unawaited(_save()),
        ),
        TextField(
          controller: _note,
          maxLength: 200,
          decoration: const InputDecoration(labelText: 'Nota (opcional)'),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => unawaited(_save()),
        child: const Text('Guardar'),
      ),
    ],
  );
}

// ------------------------------------------------------------ Nueva deuda

/// Crea una deuda (opcionalmente con [personId]) o edita [existing].
Future<void> showDebtEditor(
  BuildContext context, {
  String? personId,
  Debt? existing,
}) => _sheet(context, _DebtEditor(personId: personId, existing: existing));

class _DebtEditor extends ConsumerStatefulWidget {
  const _DebtEditor({this.personId, this.existing});

  final String? personId;
  final Debt? existing;

  @override
  ConsumerState<_DebtEditor> createState() => _DebtEditorState();
}

class _DebtEditorState extends ConsumerState<_DebtEditor> {
  final _amount = TextEditingController();
  final _exchange = ExchangeForm();
  final _description = TextEditingController(text: 'Préstamo');
  final _files = AttachmentDrafts();
  late String? _personId = widget.existing?.person.id ?? widget.personId;
  DebtDirection _direction = DebtDirection.owedToMe;
  late LocalDate _date = widget.existing?.account.openingDate ?? ref.today;
  LocalDate? _dueDate;
  bool _movesMoney = true;
  String? _accountId;
  String? _error;
  bool _saving = false;

  Debt? get _existing => widget.existing;

  /// Moneda de la deuda.
  String get _currencyCode =>
      _existing?.account.currencyCode ??
      _exchange.currency ??
      ref.read(profileProvider).value?.mainCurrencyCode ??
      Currencies.cop.code;

  /// Si el dinero sale o entra ahora a una cuenta en otra moneda, hay que
  /// convertirlo.
  Conversion get _conversion {
    final account = _existing == null && _movesMoney
        ? _accountById(ref, _accountId)
        : null;
    return Conversion(
      main: account?.currencyCode ?? _currencyCode,
      chosen: _currencyCode,
    );
  }

  @override
  void initState() {
    super.initState();
    final e = _existing;
    if (e != null) {
      _direction = e.direction;
      _description.text = e.description;
      _dueDate = e.dueDate;
      final initial = e.account.openingBalance.abs();
      _amount.text = MoneyFormatter.format(initial, withSymbol: false);
      return;
    }
    // Por defecto, la cuenta más reciente de la que salió dinero.
    final last = (ref.read(transactionsProvider).value ?? const [])
        .map((t) => t.mainLine.accountId)
        .firstOrNull;
    final options = _moneyAccounts(ref, _currencyCode);
    _accountId = options.any((a) => a.id == last)
        ? last
        : options.firstOrNull?.id;
  }

  @override
  void dispose() {
    _amount.dispose();
    _exchange.dispose();
    _description.dispose();
    _files.dispose();
    super.dispose();
  }

  Future<void> _addPerson() async {
    final id = await showPersonDialog(context, ref);
    if (id != null) setState(() => _personId = id);
  }

  Future<void> _save() async {
    final currency = Currencies.byCode(_currencyCode);
    final amount = MoneyFormatter.tryParse(_amount.text, currency);
    final repo = ref.read(debtRepositoryProvider);
    final existing = _existing;
    if (_personId == null) {
      setState(() => _error = 'Elige o agrega la persona.');
      return;
    }
    if (existing == null && _movesMoney && _accountId == null) {
      setState(() => _error = 'Elige la cuenta del dinero.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (existing != null) {
        await repo.updateDebt(
          existing.id,
          DebtEditInput(
            personId: _personId!,
            description: _description.text,
            initialAmount: amount ?? Money.zero(_currencyCode),
            dueDate: _dueDate,
          ),
        );
      } else {
        if (amount == null || !amount.isPositive) {
          throw const DomainException('Escribe un importe válido.');
        }
        ({Money amount, ExchangeRate rate})? moved;
        if (_movesMoney) {
          final resolved = _exchange.resolve(_conversion, amount);
          if (resolved.exchange case final x?) {
            moved = (amount: resolved.amount, rate: x.rate);
          }
        }
        await _files.recordAccount(
          ref,
          () => repo.createDebt(
            DebtInput(
              personId: _personId!,
              direction: _direction,
              amount: amount,
              date: _date,
              description: _description.text,
              dueDate: _dueDate,
              accountId: _movesMoney ? _accountId : null,
              moved: moved,
            ),
          ),
        );
      }
      if (!mounted) return;
      Navigator.of(context)
          .pop(existing == null ? 'Deuda registrada' : 'Deuda actualizada');
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: '¿Eliminar esta deuda?',
      message:
          'Solo se puede eliminar si no tiene movimientos. Si tiene un '
          'préstamo o pagos registrados por error, elimínalos desde el '
          'historial.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(debtRepositoryProvider).deleteDebtIfUnused(_existing!.id);
      if (mounted) Navigator.of(context).pop('Deuda eliminada');
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.today;
    final people = [
      for (final p in ref.watch(peopleProvider).value ?? const <Person>[])
        if (!p.isArchived || p.id == _personId) p,
    ];
    ref.watch(accountBalancesProvider);
    final existing = _existing;
    final isEditing = existing != null;
    final owedToMe = _direction == DebtDirection.owedToMe;
    final currency = Currencies.byCode(_currencyCode);

    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: isEditing ? 'Guardar cambios' : 'Registrar deuda',
        onSave: () => unawaited(_save()),
        onDelete: isEditing ? () => unawaited(_delete()) : null,
        busy: _saving,
      ),
      children: [
        Text(
          isEditing ? 'Editar deuda' : 'Nueva deuda',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                borderRadius: BorderRadius.circular(AppRadii.field),
                key: ValueKey('person-$_personId-${people.length}'),
                isExpanded: true,
                initialValue: people.any((p) => p.id == _personId)
                    ? _personId
                    : null,
                decoration: const InputDecoration(labelText: 'Persona'),
                hint: people.isEmpty
                    ? const Text('Agrega una persona →')
                    : null,
                items: [
                  for (final p in people)
                    DropdownMenuItem(value: p.id, child: Text(p.name)),
                ],
                onChanged: (id) => setState(() => _personId = id),
              ),
            ),
            IconButton(
              key: const Key('add-person'),
              tooltip: 'Nueva persona',
              icon: const Icon(Icons.person_add_alt_outlined),
              onPressed: () => unawaited(_addPerson()),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (!isEditing)
          SegmentedButton<DebtDirection>(
            segments: const [
              ButtonSegment(
                value: DebtDirection.owedToMe,
                label: Text('Me debe'),
              ),
              ButtonSegment(value: DebtDirection.iOwe, label: Text('Le debo')),
            ],
            selected: {_direction},
            showSelectedIcon: false,
            onSelectionChanged: (s) => setState(() => _direction = s.first),
          )
        else
          Text(_direction.label, style: theme.textTheme.titleSmall),
        const SizedBox(height: 12),
        if (isEditing)
          MoneyField(
            key: const Key('debt-amount'),
            controller: _amount,
            currency: currency,
            label: 'Importe inicial (sin mover dinero)',
            helperText:
                'Lo que ya se debía al registrarla. Los préstamos y pagos se '
                'corrigen desde sus movimientos.',
          )
        else ...[
          CurrencyAmountField(
            key: const Key('debt-amount'),
            controller: _amount,
            conversion: _conversion,
            onCurrency: (code) => setState(() => _exchange.currency = code),
            autofocus: true,
          ),
          ExchangeSection(
            form: _exchange,
            conversion: _conversion,
            amount: _amount,
            onChanged: () => setState(() {}),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          key: const Key('debt-description'),
          controller: _description,
          maxLength: DebtRules.maxDescription,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Descripción',
            counterText: '',
          ),
        ),
        if (!isEditing) ...[
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(
              owedToMe
                  ? 'Le entregué el dinero ahora'
                  : 'Recibí el dinero ahora',
            ),
            subtitle: Text(
              _movesMoney
                  ? (owedToMe
                        ? 'Sale de una de tus cuentas (no es un gasto).'
                        : 'Entra a una de tus cuentas (no es un ingreso).')
                  : 'La deuda ya existía: no se mueve dinero.',
            ),
            value: _movesMoney,
            onChanged: (v) => setState(() => _movesMoney = v),
          ),
          if (_movesMoney)
            AccountDropdown(
              label: owedToMe ? 'Salió de' : 'Entró a',
              value: _accountId,
              options: _moneyAccounts(ref, _currencyCode),
              onChanged: (id) => setState(() => _accountId = id),
            ),
          // Sin movimiento de dinero no hay dónde guardarlos.
          if (_movesMoney) ...[
            const SizedBox(height: 12),
            AttachmentsSection(drafts: _files),
          ],
          const SizedBox(height: 12),
          DateChip(
            date: _date,
            today: today,
            onChanged: (d) => setState(() => _date = d),
          ),
        ],
        const SizedBox(height: 8),
        Row(
          children: [
            ActionChip(
              avatar: const Icon(Icons.event_outlined, size: 18),
              label: Text(
                _dueDate == null
                    ? 'Sin vencimiento'
                    : 'Vence: ${DateLabels.short(_dueDate!, today: today)}',
              ),
              onPressed: () => unawaited(() async {
                final picked = await showSoftDatePicker(
                  context: context,
                  initialDate: (_dueDate ?? today.addDays(30)).toDateTime(),
                  firstDate: _date.toDateTime(),
                  lastDate: today.addDays(3660).toDateTime(),
                );
                if (picked != null) {
                  setState(() => _dueDate = LocalDate.fromDateTime(picked));
                }
              }()),
            ),
            if (_dueDate != null)
              IconButton(
                tooltip: 'Quitar vencimiento',
                icon: const Icon(Icons.close),
                onPressed: () => setState(() => _dueDate = null),
              ),
          ],
        ),
      ],
    );
  }
}

// -------------------------------------------------- Pago o préstamo nuevo

/// Registra un pago ([isPayment]) o un préstamo adicional de [debt], o edita
/// [existing] (un préstamo o pago de deuda ya registrado).
Future<void> showDebtMovementSheet(
  BuildContext context, {
  Debt? debt,
  bool isPayment = true,
  TransactionView? existing,
}) => _sheet(
  context,
  _DebtMovementSheet(debt: debt, isPayment: isPayment, existing: existing),
);

class _DebtMovementSheet extends ConsumerStatefulWidget {
  const _DebtMovementSheet({required this.isPayment, this.debt, this.existing});

  final Debt? debt;
  final bool isPayment;
  final TransactionView? existing;

  @override
  ConsumerState<_DebtMovementSheet> createState() => _DebtMovementState();
}

class _DebtMovementState extends ConsumerState<_DebtMovementSheet> {
  final _amount = TextEditingController();
  final _exchange = ExchangeForm();
  final _note = TextEditingController();
  final _files = AttachmentDrafts();
  late LocalDate _date = widget.existing?.date ?? ref.today;
  String? _accountId;
  String? _error;
  bool _saving = false;

  TransactionView? get _existing => widget.existing;
  bool get _isPayment => _existing == null
      ? widget.isPayment
      : _existing!.type == TransactionType.debtPayment;

  Debt? get _debt {
    final id = widget.debt?.id ?? _existing?.debtLine?.accountId;
    return (ref.read(debtsProvider).value ?? const <Debt>[])
            .where((d) => d.id == id)
            .firstOrNull ??
        widget.debt;
  }

  /// Lo pendiente sin contar este movimiento (al editar un pago).
  Money? get _pending {
    final debt = _debt;
    if (debt == null) return null;
    final e = _existing;
    final paid = e?.debtLine?.amount.abs();
    return paid != null && _isPayment ? debt.pending + paid : debt.pending;
  }

  /// El importe se escribe en la moneda de la deuda; si la cuenta está en
  /// otra, se convierte.
  Conversion _conversionFor(Debt debt) => Conversion(
    main:
        _accountById(ref, _accountId)?.currencyCode ??
        debt.account.currencyCode,
    other: debt.account.currencyCode,
    chosen: _exchange.currency ?? debt.account.currencyCode,
  );

  @override
  void initState() {
    super.initState();
    final e = _existing;
    if (e != null) {
      _accountId = e.mainLine.accountId;
      _note.text = e.description ?? '';
      _exchange.show(_amount, e.amount, e.exchange);
      return;
    }
    final debt = _debt!;
    final options = _moneyAccounts(ref, debt.account.currencyCode);
    _accountId = options.firstOrNull?.id;
    if (_isPayment && debt.pending.isPositive) {
      _amount.text = MoneyFormatter.format(debt.pending, withSymbol: false);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _exchange.dispose();
    _note.dispose();
    _files.dispose();
    super.dispose();
  }

  String _title(Debt debt) {
    final name = debt.person.name;
    final owedToMe = debt.direction == DebtDirection.owedToMe;
    return switch ((_isPayment, owedToMe)) {
      (true, true) => '$name te pagó',
      (true, false) => 'Pagarle a $name',
      (false, true) => 'Prestarle más a $name',
      (false, false) => '$name te prestó más',
    };
  }

  Future<void> _save() async {
    final debt = _debt;
    if (debt == null || _accountId == null) {
      setState(() => _error = 'Elige la cuenta.');
      return;
    }
    final conversion = _conversionFor(debt);
    final typed = MoneyFormatter.tryParse(
      _amount.text,
      Currencies.byCode(conversion.currency),
    );
    if (typed == null || !typed.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    final Money amount;
    final CurrencyExchange? exchange;
    try {
      (:amount, :exchange) = _exchange.resolve(conversion, typed);
    } on DomainException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    final TransactionDraft draft = _isPayment
        ? DebtPaymentDraft(
            date: _date,
            amount: amount,
            exchange: exchange,
            accountId: _accountId!,
            debtId: debt.id,
            description: _note.text,
          )
        : LoanDraft(
            date: _date,
            amount: amount,
            exchange: exchange,
            accountId: _accountId!,
            debtId: debt.id,
            description: _note.text,
          );
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(ledgerRepositoryProvider);
    try {
      if (_existing case final e?) {
        await repo.update(e.id, draft);
      } else {
        await _files.record(ref, () => repo.record(draft));
      }
      if (!mounted) return;
      Navigator.of(context).pop(
        _isPayment
            ? 'Pago registrado: ${MoneyFormatter.format(typed)}'
            : 'Préstamo registrado: ${MoneyFormatter.format(typed)}',
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    try {
      final deleted = await confirmAndDeleteTransaction(
        context,
        ref,
        _existing!,
      );
      if (deleted && mounted) navigator.pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(debtsProvider)
      ..watch(accountBalancesProvider);
    final theme = Theme.of(context);
    final debt = _debt;
    if (debt == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Text('No se encontró la deuda de este movimiento.'),
      );
    }
    final owedToMe = debt.direction == DebtDirection.owedToMe;
    final pending = _pending!;
    final isEditing = _existing != null;

    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: isEditing ? 'Guardar cambios' : 'Registrar',
        onSave: () => unawaited(_save()),
        onDelete: isEditing ? () => unawaited(_delete()) : null,
        busy: _saving,
      ),
      children: [
        Text(_title(debt), style: theme.textTheme.titleLarge),
        Text(
          '${debt.description} · pendiente '
          '${MoneyFormatter.format(debt.pending)} de '
          '${MoneyFormatter.format(debt.total)}',
        ),
        const SizedBox(height: 16),
        CurrencyAmountField(
          key: const Key('debt-movement-amount'),
          controller: _amount,
          conversion: _conversionFor(debt),
          onCurrency: (code) => setState(() => _exchange.currency = code),
          helperText: _isPayment
              ? 'Pagos parciales permitidos, hasta '
                    '${MoneyFormatter.format(pending)}.'
              : null,
          autofocus: !isEditing,
        ),
        ExchangeSection(
          form: _exchange,
          conversion: _conversionFor(debt),
          amount: _amount,
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 12),
        AccountDropdown(
          label: _isPayment == owedToMe ? 'Entró a' : 'Salió de',
          value: _accountId,
          options: _moneyAccounts(
            ref,
            debt.account.currencyCode,
            keepId: _accountId,
          ),
          onChanged: (id) => setState(() => _accountId = id),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _note,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nota (opcional)',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        AttachmentsSection(transactionId: _existing?.id, drafts: _files),
        const SizedBox(height: 12),
        DateChip(
          date: _date,
          today: ref.today,
          firstDate: debt.account.openingDate,
          onChanged: (d) => setState(() => _date = d),
        ),
      ],
    );
  }
}

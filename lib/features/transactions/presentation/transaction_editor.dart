import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';

/// Abre el registro rápido. Con [existing], edita ese movimiento.
Future<void> showTransactionEditor(
  BuildContext context, {
  TransactionView? existing,
  TransactionType initialType = TransactionType.expense,
}) async {
  // Un aviso anterior ("Gasto registrado…") taparía el botón Guardar.
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) =>
        TransactionEditor(existing: existing, initialType: initialType),
  );
  if (result != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
      );
  }
}

class TransactionEditor extends ConsumerStatefulWidget {
  const TransactionEditor({
    this.existing,
    this.initialType = TransactionType.expense,
    super.key,
  });

  final TransactionView? existing;
  final TransactionType initialType;

  @override
  ConsumerState<TransactionEditor> createState() => _TransactionEditorState();
}

class _TransactionEditorState extends ConsumerState<TransactionEditor> {
  final _amount = TextEditingController();
  final _description = TextEditingController();
  late TransactionType _type;
  late LocalDate _date;
  String? _categoryId;
  String? _accountId; // gasto: paga · ingreso: recibe · transferencia: origen
  String? _toAccountId; // solo transferencia
  String? _error;
  bool _saving = false;

  TransactionDraft? get _original => widget.existing?.toDraft();
  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final original = _original;
    if (original == null) {
      _type = widget.initialType;
      _date = ref.today;
      _applyDefaults();
      return;
    }
    _type = original.type;
    _date = original.date;
    _description.text = original.description ?? '';
    _amount.text = MoneyFormatter.format(original.amount, withSymbol: false);
    switch (original) {
      case IncomeDraft(:final accountId, :final categoryId):
      case ExpenseDraft(:final accountId, :final categoryId):
        _accountId = accountId;
        _categoryId = categoryId;
      case TransferDraft(:final fromAccountId, :final toAccountId):
        _accountId = fromAccountId;
        _toAccountId = toAccountId;
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  /// Valores predeterminados inteligentes: la última cuenta y categoría
  /// usadas en este tipo de movimiento (siempre se pueden cambiar).
  void _applyDefaults() {
    final txs = ref.read(transactionsProvider).value ?? const [];
    final last = txs.where((t) => t.type == _type).firstOrNull;
    final sources = _accountOptions(forDestination: false);
    final destinations = _accountOptions(forDestination: true);
    final categories = _categoryOptions();

    String? pick(String? preferred, List<Account> options) =>
        options.any((a) => a.id == preferred)
        ? preferred
        : options.firstOrNull?.id;

    switch (_type) {
      case TransactionType.expense:
        _accountId = pick(last?.source?.accountId ?? _accountId, sources);
      case TransactionType.income:
        _accountId = pick(
          last?.destination?.accountId ?? _accountId,
          destinations,
        );
      case TransactionType.transfer:
        _accountId = pick(last?.source?.accountId ?? _accountId, sources);
        _toAccountId = pick(
          last?.destination?.accountId,
          destinations.where((a) => a.id != _accountId).toList(),
        );
    }
    _categoryId = categories.any((c) => c.id == last?.categoryId)
        ? last?.categoryId
        : null;
  }

  /// Cuentas válidas para el rol indicado. Incluye la cuenta original aunque
  /// esté archivada, para poder editar movimientos antiguos.
  List<Account> _accountOptions({required bool forDestination}) {
    final all = ref.read(accountBalancesProvider).value ?? const [];
    bool allowed(Account a) {
      final ok = switch (_type) {
        TransactionType.expense =>
          a.group == AccountGroup.available || a.kind == AccountKind.creditCard,
        TransactionType.income ||
        TransactionType.transfer => a.group == AccountGroup.available,
      };
      final keep = a.id == _accountId || a.id == _toAccountId;
      return ok && (!a.isArchived || (_isEditing && keep));
    }

    return [
      for (final b in all)
        if (allowed(b.account)) b.account,
    ];
  }

  List<Category> _categoryOptions() {
    final kind = switch (_type) {
      TransactionType.income => CategoryKind.income,
      _ => CategoryKind.expense,
    };
    final all = ref.read(categoriesProvider).value ?? const [];
    return [
      for (final c in all)
        if (c.kind == kind && (!c.isArchived || c.id == _categoryId)) c,
    ];
  }

  Currency get _currency {
    final all = ref.read(accountBalancesProvider).value ?? const [];
    final account = all
        .map((b) => b.account)
        .where((a) => a.id == _accountId)
        .firstOrNull;
    final code =
        account?.currencyCode ??
        ref.read(profileProvider).value?.mainCurrencyCode ??
        Currencies.cop.code;
    return Currencies.byCode(code);
  }

  Future<void> _save() async {
    final amount = MoneyFormatter.tryParse(_amount.text, _currency);
    if (amount == null || !amount.isPositive) {
      setState(() => _error = 'Escribe un importe válido.');
      return;
    }
    final draft = _buildDraft(amount);
    if (draft == null) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(ledgerRepositoryProvider);
    try {
      if (_isEditing) {
        await repo.update(widget.existing!.id, draft);
      } else {
        await repo.record(draft);
      }
      if (!mounted) return;
      Navigator.of(context).pop(
        _isEditing
            ? 'Movimiento actualizado'
            : '${_type.label} registrado: ${MoneyFormatter.format(amount)}',
      );
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  TransactionDraft? _buildDraft(Money amount) {
    final description = _description.text;
    String? missing;
    if (_accountId == null) missing = 'Selecciona una cuenta.';
    if (_type != TransactionType.transfer && _categoryId == null) {
      missing = 'Selecciona una categoría.';
    }
    if (_type == TransactionType.transfer && _toAccountId == null) {
      missing = 'Selecciona la cuenta de destino.';
    }
    if (missing != null) {
      setState(() => _error = missing);
      return null;
    }
    return switch (_type) {
      TransactionType.expense => ExpenseDraft(
        date: _date,
        amount: amount,
        accountId: _accountId!,
        categoryId: _categoryId!,
        description: description,
      ),
      TransactionType.income => IncomeDraft(
        date: _date,
        amount: amount,
        accountId: _accountId!,
        categoryId: _categoryId!,
        description: description,
      ),
      TransactionType.transfer => TransferDraft(
        date: _date,
        amount: amount,
        fromAccountId: _accountId!,
        toAccountId: _toAccountId!,
        description: description,
      ),
    };
  }

  Future<void> _delete() async {
    final existing = widget.existing!;
    final consequence = switch (existing.type) {
      TransactionType.transfer =>
        'Las dos cuentas volverán al saldo que tenían sin esta transferencia.',
      _ =>
        'El saldo de "${existing.lines.first.accountName}" se recalculará '
            'automáticamente.',
    };
    final ok = await confirmAction(
      context,
      title: '¿Eliminar este movimiento?',
      message:
          '${existing.type.label} de '
          '${MoneyFormatter.format(existing.amount)}.\n\n$consequence',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!ok || !mounted) return;

    final repo = ref.read(ledgerRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await repo.delete(existing.id);
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Movimiento eliminado'),
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: () => unawaited(repo.undoDelete(existing.id)),
          ),
        ),
      );
  }

  Future<void> _pickDate() async {
    final today = ref.today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.toDateTime(),
      firstDate: DateTime(2000),
      lastDate: today.addDays(366).toDateTime(),
    );
    if (picked != null) setState(() => _date = LocalDate.fromDateTime(picked));
  }

  @override
  Widget build(BuildContext context) {
    // Mantiene las listas al día si cambian mientras el panel está abierto.
    ref
      ..watch(accountBalancesProvider)
      ..watch(categoriesProvider);
    final theme = Theme.of(context);
    final sources = _accountOptions(forDestination: false);
    final destinations = _accountOptions(forDestination: true);
    final categories = _categoryOptions();
    final currency = _currency;

    // Campos desplazables arriba y acciones FIJAS abajo: el botón Guardar
    // siempre queda visible sobre el teclado (pocos pasos para modificar).
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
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
                      _error = null;
                      _applyDefaults();
                    }),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('amount'),
                    controller: _amount,
                    autofocus: !_isEditing,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      MoneyInputFormatter(maxDecimals: currency.minorUnits),
                    ],
                    style: theme.textTheme.headlineMedium,
                    decoration: InputDecoration(
                      prefixText: '${currency.symbol} ',
                      hintText: '0',
                      labelText: 'Importe',
                    ),
                    onSubmitted: (_) => unawaited(_save()),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('description'),
                    controller: _description,
                    maxLength: 200,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Descripción (opcional)',
                      counterText: '',
                    ),
                  ),
                  if (_type != TransactionType.transfer) ...[
                    const SizedBox(height: 16),
                    Text('Categoría', style: theme.textTheme.labelLarge),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        for (final c in categories)
                          ChoiceChip(
                            label: Text('${c.emoji} ${c.name}'),
                            selected: c.id == _categoryId,
                            onSelected: (_) =>
                                setState(() => _categoryId = c.id),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  _AccountDropdown(
                    label: switch (_type) {
                      TransactionType.expense => 'Pagado con',
                      TransactionType.income => 'Recibido en',
                      TransactionType.transfer => 'Desde',
                    },
                    value: _accountId,
                    options: _type == TransactionType.income
                        ? destinations
                        : sources,
                    onChanged: (id) => setState(() => _accountId = id),
                  ),
                  if (_type == TransactionType.transfer) ...[
                    const SizedBox(height: 12),
                    _AccountDropdown(
                      label: 'Hacia',
                      value: _toAccountId,
                      options: destinations
                          .where((a) => a.id != _accountId)
                          .toList(),
                      onChanged: (id) => setState(() => _toAccountId = id),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: ActionChip(
                      avatar: const Icon(
                        Icons.calendar_today_outlined,
                        size: 18,
                      ),
                      label: Text(DateLabels.short(_date, today: ref.today)),
                      onPressed: () => unawaited(_pickDate()),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                Row(
                  children: [
                    if (_isEditing) ...[
                      IconButton.outlined(
                        tooltip: 'Eliminar movimiento',
                        onPressed: _saving ? null : () => unawaited(_delete()),
                        icon: const Icon(Icons.delete_outline),
                        color: theme.colorScheme.error,
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: FilledButton(
                        onPressed: _saving ? null : () => unawaited(_save()),
                        child: Text(_isEditing ? 'Guardar cambios' : 'Guardar'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _AccountDropdown extends StatelessWidget {
  const _AccountDropdown({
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
      isExpanded: true,
      // La clave fuerza a reconstruir el campo cuando cambia la selección
      // desde fuera (p. ej. al cambiar el tipo de movimiento).
      key: ValueKey('$label-$valid-${options.length}'),
      initialValue: valid,
      decoration: InputDecoration(labelText: label),
      hint: options.isEmpty ? const Text('No hay cuentas disponibles') : null,
      items: [
        for (final a in options)
          DropdownMenuItem(
            value: a.id,
            child: Text(
              a.isArchived ? '${a.name} (archivada)' : a.name,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

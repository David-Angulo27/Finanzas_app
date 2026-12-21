import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/errors.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/rates/conversion.dart';
import '../../../domain/sharing/share_summary.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../attachments/presentation/attachments_section.dart';
import '../../rates/presentation/currency_fields.dart';
import '../../sharing/presentation/share_preview_page.dart';
import '../../transactions/presentation/transaction_actions.dart';
import 'debt_sheets.dart';

/// Valores con los que se abre el panel (p. ej. desde el registro de un
/// gasto que se decide dividir).
typedef SharedExpenseSeed = ({
  Money? amount,
  String rateText,
  String? description,
  String? categoryId,
  String? accountId,
  List<AttachmentFile> files,
});

/// Divide un gasto entre varias personas, o edita [existing].
Future<void> showSharedExpenseSheet(
  BuildContext context, {
  TransactionView? existing,
  SharedExpenseSeed? seed,
}) async {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _SharedExpenseSheet(existing: existing, seed: seed),
  );
  if (result != null) {
    messenger.showSnackBar(
      SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
    );
  }
}

class _SharedExpenseSheet extends ConsumerStatefulWidget {
  const _SharedExpenseSheet({this.existing, this.seed});

  final TransactionView? existing;
  final SharedExpenseSeed? seed;

  @override
  ConsumerState<_SharedExpenseSheet> createState() => _SharedState();
}

class _SharedState extends ConsumerState<_SharedExpenseSheet> {
  final _total = TextEditingController();
  final _exchange = ExchangeForm();
  final _description = TextEditingController();
  late final _files = AttachmentDrafts(widget.seed?.files ?? const []);
  late LocalDate _date = widget.existing?.date ?? ref.today;
  String? _categoryId;
  String? _accountId;

  /// Quién pagó: `null` = yo.
  String? _payer;

  /// Participantes en orden; `null` = yo.
  final List<String?> _participants = [null];
  bool _equal = true;
  final _custom = <String?, TextEditingController>{};

  /// Deudas ya creadas por persona (al editar): se conservan.
  final _debtIds = <String?, String>{};
  String? _payerDebtId;
  String? _error;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    if (existing != null) {
      final d = existing.toDraft() as SharedExpenseDraft;
      _exchange.show(_total, d.amount, d.exchange);
      _description.text = d.description ?? '';
      _categoryId = d.categoryId;
      _accountId = d.paidByAccountId;
      _payer = d.payerPersonId;
      _payerDebtId = d.payerDebtId;
      _participants
        ..clear()
        ..addAll([
          for (final p in d.parts)
            if (!p.isMine || p.share.isPositive) p.personId,
        ]);
      for (final p in d.parts) {
        if (p.debtId case final id?) _debtIds[p.personId] = id;
      }
      final equal = SharedExpenseRules.splitEqually(
        d.amount,
        _participants.length,
        first: _firstForRemainder,
      );
      final actual = [
        for (final id in _participants)
          d.parts.firstWhere((p) => p.personId == id).share,
      ];
      _equal = _listEquals(equal, actual);
      for (final p in d.parts) {
        _controller(p.personId).text = MoneyFormatter.format(
          p.share,
          withSymbol: false,
        );
      }
      return;
    }
    final seed = widget.seed;
    if (seed?.amount case final a?) {
      _total.text = MoneyFormatter.format(a, withSymbol: false);
    }
    _description.text = seed?.description ?? '';
    _categoryId = seed?.categoryId;
    final options = _payerAccounts();
    _accountId = options.any((a) => a.id == seed?.accountId)
        ? seed?.accountId
        : options.firstOrNull?.id;
    _exchange
      ..currency = seed?.amount?.currencyCode
      ..rate.text = seed?.rateText ?? '';
  }

  @override
  void dispose() {
    _total.dispose();
    _exchange.dispose();
    _description.dispose();
    _files.dispose();
    for (final c in _custom.values) {
      c.dispose();
    }
    super.dispose();
  }

  static bool _listEquals(List<Money> a, List<Money> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  TextEditingController _controller(String? personId) =>
      _custom.putIfAbsent(personId, TextEditingController.new);

  Currency get _currency {
    final account = _payerAccounts()
        .where((a) => a.id == _accountId)
        .firstOrNull;
    return Currencies.byCode(
      account?.currencyCode ??
          widget.existing?.currencyCode ??
          ref.read(profileProvider).value?.mainCurrencyCode ??
          Currencies.cop.code,
    );
  }

  /// Moneda en la que se escribe el total; las partes van en la de la
  /// cuenta.
  Conversion get _conversion =>
      Conversion(main: _currency.code, chosen: _exchange.currency);

  Money? get _typedTotal => MoneyFormatter.tryParse(
    _total.text,
    Currencies.byCode(_conversion.currency),
  );

  List<Account> _payerAccounts() => [
    for (final b
        in ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
      if ((b.account.group == AccountGroup.available ||
              b.account.kind == AccountKind.creditCard) &&
          (!b.account.isArchived || b.account.id == _accountId))
        b.account,
  ];

  /// El sobrante del reparto va a quien pagó (si participa).
  int get _firstForRemainder {
    final i = _participants.indexOf(_payer);
    return i < 0 ? 0 : i;
  }

  Map<String, Person> get _people => {
    for (final p in ref.read(peopleProvider).value ?? const <Person>[]) p.id: p,
  };

  String _name(String? personId) =>
      personId == null ? 'Yo' : _people[personId]?.name ?? '?';

  /// Partes según el modo; `null` si falta el total o un importe.
  List<Money>? _shares() {
    final total = _exchange.tryResolve(_conversion, _typedTotal)?.amount;
    if (total == null || _participants.isEmpty) return null;
    if (_equal) {
      return SharedExpenseRules.splitEqually(
        total,
        _participants.length,
        first: _firstForRemainder,
      );
    }
    final shares = <Money>[];
    for (final id in _participants) {
      final m = MoneyFormatter.tryParse(_controller(id).text, _currency);
      if (m == null) return null;
      shares.add(m);
    }
    return shares;
  }

  Future<void> _addPerson() async {
    final id = await showPersonDialog(context, ref);
    if (id != null) setState(() => _participants.add(id));
  }

  void _toggle(String? personId) => setState(() {
    if (_participants.contains(personId)) {
      _participants.remove(personId);
      if (_payer == personId) _payer = null;
    } else {
      _participants.add(personId);
    }
  });

  Future<void> _save() async {
    final typed = _typedTotal;
    if (typed == null || !typed.isPositive) {
      setState(() => _error = 'Escribe el total y la parte de cada persona.');
      return;
    }
    final Money total;
    final CurrencyExchange? exchange;
    try {
      (amount: total, :exchange) = _exchange.resolve(_conversion, typed);
    } on DomainException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    final shares = _shares();
    if (shares == null) {
      setState(() => _error = 'Escribe el total y la parte de cada persona.');
      return;
    }
    if (_categoryId == null) {
      setState(() => _error = 'Selecciona una categoría.');
      return;
    }
    if (_payer == null && _accountId == null) {
      setState(() => _error = 'Elige con qué pagaste.');
      return;
    }
    final parts = [
      for (final (i, id) in _participants.indexed)
        SharedPart(personId: id, share: shares[i], debtId: _debtIds[id]),
      // Si no participo, mi parte es cero (pagué por los demás).
      if (!_participants.contains(null))
        SharedPart(share: Money.zero(total.currencyCode)),
    ];
    final draft = SharedExpenseDraft(
      date: _date,
      amount: total,
      categoryId: _categoryId!,
      parts: parts,
      paidByAccountId: _payer == null ? _accountId : null,
      payerPersonId: _payer,
      payerDebtId: _payer == null ? null : _payerDebtId,
      description: _description.text,
      exchange: exchange,
    );
    setState(() {
      _saving = true;
      _error = null;
    });
    final repo = ref.read(ledgerRepositoryProvider);
    try {
      if (widget.existing case final e?) {
        await repo.update(e.id, draft);
      } else {
        await _files.record(ref, () => repo.record(draft));
      }
      if (!mounted) return;
      Navigator.of(context).pop(
        _isEditing
            ? 'Gasto compartido actualizado'
            : 'Gasto compartido: tu parte '
                  '${MoneyFormatter.format(draft.myShare)}',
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
        widget.existing!,
      );
      if (deleted && mounted) navigator.pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  /// "pagada" / "pendiente $X" de la parte de [personId] (al editar).
  String? _status(String? personId, List<Debt> debts) {
    // Pagué yo: cada persona me debe su parte. Pagó otra: yo le debo la mía.
    final id = _payer == null
        ? _debtIds[personId]
        : personId == null
        ? _payerDebtId
        : null;
    final debt = debts.where((d) => d.id == id).firstOrNull;
    if (debt == null) return null;
    return debt.isSettled
        ? 'pagada'
        : 'pendiente ${MoneyFormatter.format(debt.pending)}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final people = [
      for (final p in ref.watch(peopleProvider).value ?? const <Person>[])
        if (!p.isArchived || _participants.contains(p.id)) p,
    ];
    final categories = [
      for (final c in ref.watch(categoriesProvider).value ?? const <Category>[])
        if (c.kind == CategoryKind.expense &&
            (!c.isArchived || c.id == _categoryId))
          c,
    ];
    final debts = ref.watch(debtsProvider).value ?? const <Debt>[];
    ref.watch(accountBalancesProvider);
    final currency = _currency;
    final shares = _shares();
    final myIndex = _participants.indexOf(null);
    final myShare = shares == null || myIndex < 0
        ? Money.zero(currency.code)
        : shares[myIndex];
    final othersTotal = shares == null
        ? null
        : shares.fold(Money.zero(currency.code), (a, b) => a + b) - myShare;

    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: _isEditing ? 'Guardar cambios' : 'Guardar',
        onSave: () => unawaited(_save()),
        onDelete: _isEditing ? () => unawaited(_delete()) : null,
        busy: _saving,
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Gasto compartido',
                style: theme.textTheme.titleLarge,
              ),
            ),
            // Lo guardado, no lo que se está editando (D88).
            if (widget.existing case final saved?)
              IconButton(
                key: const Key('shared-share'),
                tooltip: 'Compartir',
                icon: const Icon(Icons.share_outlined),
                onPressed: () => unawaited(
                  showSharePreview(
                    context,
                    ShareRules.ofTransaction(saved),
                    transactionId: saved.id,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 12),
        CurrencyAmountField(
          key: const Key('shared-total'),
          controller: _total,
          conversion: _conversion,
          onCurrency: (code) => setState(() => _exchange.currency = code),
          label: 'Total de la cuenta',
          autofocus: !_isEditing && widget.seed?.amount == null,
          onChanged: (_) => setState(() {}),
        ),
        ExchangeSection(
          form: _exchange,
          conversion: _conversion,
          amount: _total,
          onChanged: () => setState(() {}),
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('shared-description'),
          controller: _description,
          maxLength: 200,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Descripción (p. ej. "Cena cumpleaños")',
            counterText: '',
          ),
        ),
        const SizedBox(height: 12),
        AttachmentsSection(transactionId: widget.existing?.id, drafts: _files),
        const SizedBox(height: 12),
        Text('Categoría', style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final c in categories)
              ChoiceChip(
                label: EmojiText('${c.emoji} ${c.name}'),
                selected: c.id == _categoryId,
                onSelected: (_) => setState(() => _categoryId = c.id),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text('¿Entre quiénes?', style: theme.textTheme.labelLarge),
            ),
            TextButton.icon(
              key: const Key('shared-add-person'),
              onPressed: () => unawaited(_addPerson()),
              icon: const Icon(Icons.person_add_alt_outlined),
              label: const Text('Persona'),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            FilterChip(
              label: const Text('Yo'),
              selected: _participants.contains(null),
              onSelected: (_) => _toggle(null),
            ),
            for (final p in people)
              FilterChip(
                label: Text(p.name),
                selected: _participants.contains(p.id),
                onSelected: (_) => _toggle(p.id),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Text('¿Quién pagó?', style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            ChoiceChip(
              label: const Text('Yo'),
              selected: _payer == null,
              onSelected: (_) => setState(() => _payer = null),
            ),
            for (final id in _participants)
              if (id != null)
                ChoiceChip(
                  label: Text(_name(id)),
                  selected: _payer == id,
                  onSelected: (_) => setState(() => _payer = id),
                ),
          ],
        ),
        if (_payer == null) ...[
          const SizedBox(height: 8),
          AccountDropdown(
            label: 'Pagado con',
            value: _accountId,
            options: _payerAccounts(),
            onChanged: (id) => setState(() => _accountId = id),
          ),
        ],
        const SizedBox(height: 16),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: true, label: Text('Partes iguales')),
            ButtonSegment(value: false, label: Text('Montos distintos')),
          ],
          selected: {_equal},
          showSelectedIcon: false,
          onSelectionChanged: (s) {
            // Al pasar a montos distintos se parte del reparto igual.
            final equal = _equal ? _shares() : null;
            setState(() {
              _equal = s.first;
              if (equal == null) return;
              for (final (k, id) in _participants.indexed) {
                _controller(id).text = MoneyFormatter.format(
                  equal[k],
                  withSymbol: false,
                );
              }
            });
          },
        ),
        const SizedBox(height: 8),
        for (final (i, id) in _participants.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    [
                      _name(id),
                      if (id == _payer) '(pagó)',
                      if (_isEditing) ?_status(id, debts),
                    ].join(' · '),
                  ),
                ),
                SizedBox(
                  width: 140,
                  child: _equal
                      ? Text(
                          shares == null
                              ? '—'
                              : MoneyFormatter.format(shares[i]),
                          textAlign: TextAlign.end,
                          style: theme.textTheme.titleSmall,
                        )
                      : TextField(
                          key: Key('share-${id ?? 'me'}'),
                          controller: _controller(id),
                          textAlign: TextAlign.end,
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            MoneyInputFormatter.forCurrency(currency),
                          ],
                          decoration: InputDecoration(
                            prefixText: '${currency.symbol} ',
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                ),
              ],
            ),
          ),
        const SizedBox(height: 8),
        if (shares != null)
          Text(
            _payer == null
                ? 'Tu gasto: ${MoneyFormatter.format(myShare)} · Te deben: '
                      '${MoneyFormatter.format(othersTotal!)}'
                : 'Tu gasto: ${MoneyFormatter.format(myShare)} · Le debes a '
                      '${_name(_payer)}: ${MoneyFormatter.format(myShare)}',
            key: const Key('shared-summary'),
            style: theme.textTheme.titleSmall,
          ),
        const SizedBox(height: 12),
        DateChip(
          date: _date,
          today: ref.today,
          onChanged: (d) => setState(() => _date = d),
        ),
      ],
    );
  }
}

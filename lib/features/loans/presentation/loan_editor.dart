import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/cards/card_cycle.dart';
import '../../../domain/cards/installment_terms.dart';
import '../../../domain/institutions/account_look.dart';
import '../../../domain/loans/loan.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../attachments/presentation/attachments_section.dart';
import '../../institutions/look_controller.dart';
import '../../institutions/presentation/look_section.dart';
import '../../permissions/permission_flow.dart';
import '../../rates/presentation/saved_rates_sheet.dart';
import 'loan_fields.dart';

/// Qué pasó en el editor: se guardó el préstamo, o se eliminó.
typedef LoanEditorResult = ({String id, bool deleted});

/// Crea o edita un préstamo.
Future<LoanEditorResult?> showLoanEditor(
  BuildContext context, {
  Loan? existing,
}) => showSoftSheet<LoanEditorResult>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => LoanEditor(existing: existing),
);

class LoanEditor extends ConsumerStatefulWidget {
  const LoanEditor({this.existing, super.key});

  final Loan? existing;

  @override
  ConsumerState<LoanEditor> createState() => _LoanEditorState();
}

class _LoanEditorState extends ConsumerState<LoanEditor> {
  late final Loan? _loan = widget.existing;
  late final LoanTerms? _was = _loan?.terms;
  late final _currency = Currencies.byCode(
    _loan?.currencyCode ??
        ref.read(profileProvider).value?.mainCurrencyCode ??
        Currencies.cop.code,
  );
  late final _name = TextEditingController(text: _loan?.name);
  late final _look = LookController(
    _name,
    LookDraft.from(
      _loan?.account.look ?? const AccountLook(),
      institutionName: _loan?.account.institution,
    ),
    country: ref.read(homeCountryProvider),
  );
  late final _principal = _money(_was?.principal);
  late final _rate = TextEditingController(text: _was?.rate?.valueText);
  late final _term = TextEditingController(text: _was?.termCount.toString());
  late final _insurance = _money(_was?.insurance);
  late final _installment = _money(_was?.installment);
  late final _paid = TextEditingController(
    text: switch (_was?.priorPaidCount) {
      null || 0 => '',
      final n => '$n',
    },
  );
  late final _pending = _money(
    _loan == null ? null : -_loan.account.openingBalance,
  );
  late InterestBasis _basis = _was?.rate?.basis ?? InterestBasis.annual;
  late LocalDate _start = _loan?.account.openingDate ?? ref.today;
  late LocalDate _firstDue = _was?.firstDue ?? _monthAfter(ref.today);

  /// Ya lo venía pagando: se escribe cuánto falta en vez de registrar la
  /// entrada del dinero.
  late bool _underway = _loan != null && _loan.disbursementId == null;

  /// Cuenta a la que llegó; nula = no registrarlo.
  String? _depositId;

  // Lo que se propone solo hasta que el usuario lo corrija.
  late bool _installmentEdited = _loan != null;
  late bool _pendingEdited = _loan != null;
  late bool _firstDueEdited = _loan != null;
  final _files = AttachmentDrafts();
  String? _error;
  bool _saving = false;

  bool get _isEditing => _loan != null;

  /// Con abonos, la cuota ya no sale del valor y el plazo del principio.
  bool get _hasExtras => _loan?.hasExtras ?? false;

  static TextEditingController _money(Money? m) => TextEditingController(
    text: m == null || m.isZero
        ? ''
        : MoneyFormatter.format(m, withSymbol: false),
  );

  static LocalDate _monthAfter(LocalDate d) =>
      CardCycle.clampDay(d.year, d.month + 1, d.day);

  @override
  void dispose() {
    _look.dispose();
    _files.dispose();
    for (final c in [
      _name,
      _principal,
      _rate,
      _term,
      _insurance,
      _installment,
      _paid,
      _pending,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Money get _zero => Money.zero(_currency.code);

  Money? _parse(TextEditingController c, {bool optional = false}) =>
      c.text.trim().isEmpty
      ? (optional ? _zero : null)
      : MoneyFormatter.tryParse(c.text, _currency);

  bool get _hasRate => _rate.text.trim().isNotEmpty;
  InterestRate? get _rateValue =>
      _hasRate ? InterestRate.tryParse(_rate.text, _basis) : null;

  int? get _termValue => switch (int.tryParse(_term.text)) {
    final n? when n >= 1 && n <= LoanRules.maxTerm => n,
    _ => null,
  };

  int get _paidValue => _underway ? int.tryParse(_paid.text) ?? 0 : 0;

  /// La cuota según el banco, con lo que se lleva escrito.
  Money? get _computedInstallment {
    final principal = _parse(_principal);
    final term = _termValue;
    final insurance = _parse(_insurance, optional: true);
    if (principal == null ||
        !principal.isPositive ||
        term == null ||
        insurance == null ||
        (_hasRate && _rateValue == null)) {
      return null;
    }
    return LoanRules.installmentFor(
      principal: principal,
      rate: _rateValue,
      count: term,
      insurance: insurance,
    );
  }

  /// Las condiciones escritas, si ya están completas.
  LoanTerms? get _terms {
    final principal = _parse(_principal);
    final term = _termValue;
    final installment = _parse(_installment);
    final insurance = _parse(_insurance, optional: true);
    if (principal == null ||
        term == null ||
        installment == null ||
        insurance == null ||
        (_hasRate && _rateValue == null)) {
      return null;
    }
    return LoanTerms(
      principal: principal,
      rate: _rateValue,
      termCount: term,
      installment: installment,
      insurance: insurance,
      firstDue: _firstDue,
      priorPaidCount: _paidValue,
    );
  }

  /// Vuelve a proponer la cuota y lo que falta con lo que se escribió.
  void _update() {
    void put(TextEditingController c, Money? value) =>
        c.text = value == null || value.isZero
        ? ''
        : MoneyFormatter.format(value, withSymbol: false);
    if (!_installmentEdited) put(_installment, _computedInstallment);
    if (!_pendingEdited) {
      final terms = _terms;
      put(
        _pending,
        terms == null ? null : LoanRules.pendingAfter(terms, _paidValue),
      );
    }
    setState(() {});
  }

  /// "En todo el préstamo son unos $4.200.000 de intereses."
  String? get _estimate {
    final terms = _terms;
    if (terms == null || !terms.principal.isPositive || _hasExtras) {
      return null;
    }
    if (terms.rate == null) return 'Sin intereses.';
    if (terms.installment <=
        terms.insurance + terms.interestOn(terms.principal)) {
      return null;
    }
    final total = LoanRules.interestOf(
      LoanRules.schedule(terms, balance: terms.principal, paidCount: 0),
      _currency.code,
    );
    return 'En todo el préstamo son unos ${MoneyFormatter.format(total)} de '
        'intereses.';
  }

  Future<void> _openRates() async {
    final saved = await showInterestRatesSheet(context);
    if (saved == null || !mounted) return;
    _rate.text = saved.rate.valueText;
    _basis = saved.rate.basis;
    _update();
  }

  Future<void> _save() async {
    final principal = _parse(_principal);
    final terms = _terms;
    final pending = _underway ? _parse(_pending) : principal;
    final problem = principal == null
        ? 'Escribe cuánto te prestaron.'
        : _hasRate && _rateValue == null
        ? 'La tasa no es válida. Escríbela, por ejemplo, 24,5.'
        : _termValue == null
        ? 'Escribe el plazo: a cuántas cuotas es el préstamo.'
        : _parse(_installment) == null
        ? 'Escribe cuánto pagas en cada cuota.'
        : terms == null
        ? 'El seguro no es un valor válido.'
        : pending == null
        ? 'Escribe cuánto te falta por pagar.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    _look.flush();
    final input = LoanInput(
      name: _name.text,
      institution: _look.value.institutionName(),
      look: _look.value.toLook(_name.text),
      terms: terms!,
      pending: pending!,
      startDate: _start,
      depositAccountId: _underway ? null : _depositId,
    );
    await _run(() async {
      final repo = ref.read(loanRepositoryProvider);
      if (_loan case final loan?) {
        await repo.update(loan.id, input);
        return (id: loan.id, deleted: false);
      }
      final id = await _files.recordAccount(ref, () => repo.create(input));
      return (id: id, deleted: false);
    });
  }

  Future<void> _toggleArchive() async {
    final loan = _loan!;
    final archived = loan.account.isArchived;
    if (!archived) {
      final ok = await confirmAction(
        context,
        title: '¿Archivar "${loan.name}"?',
        message: [
          'Se conserva todo su historial, pero no aparecerá en Inicio.',
          if (!loan.isPaidOff)
            '\nAtención: todavía debes ${MoneyFormatter.format(loan.pending)}. '
                'Esa deuda seguirá contando.',
        ].join('\n'),
        confirmLabel: 'Archivar',
      );
      if (!ok) return;
    }
    await _run(() async {
      await ref
          .read(accountRepositoryProvider)
          .setArchived(loan.id, archived: !archived);
      return (id: loan.id, deleted: false);
    });
  }

  Future<void> _delete() async {
    final loan = _loan!;
    final ok = await confirmAction(
      context,
      title: '¿Eliminar "${loan.name}"?',
      message: loan.disbursementId == null
          ? 'Se quita el préstamo y deja de contar en lo que debes.'
          : 'Se quita el préstamo, y también la entrada del dinero: la '
                'cuenta que lo recibió vuelve al saldo que tenía sin él.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!ok) return;
    await _run(() async {
      await ref.read(loanRepositoryProvider).delete(loan.id);
      return (id: loan.id, deleted: true);
    });
  }

  Future<void> _run(Future<LoanEditorResult> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await action();
      if (mounted) Navigator.of(context).pop(result);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  Widget _number(
    TextEditingController controller, {
    required String label,
    required Key key,
    String? hint,
  }) => TextField(
    key: key,
    controller: controller,
    keyboardType: TextInputType.number,
    inputFormatters: [
      FilteringTextInputFormatter.digitsOnly,
      LengthLimitingTextInputFormatter(3),
    ],
    decoration: InputDecoration(labelText: label, hintText: hint),
    onChanged: (_) => _update(),
  );

  Widget _date(
    String label,
    LocalDate date,
    ValueChanged<LocalDate> onChanged,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      DateChip(
        date: date,
        today: ref.today,
        onChanged: (d) => setState(() => onChanged(d)),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = [
      for (final b
          in ref.watch(accountBalancesProvider).value ??
              const <AccountBalance>[])
        if (b.account.group == AccountGroup.available &&
            !b.account.isArchived &&
            b.account.currencyCode == _currency.code)
          b.account,
    ];
    final estimate = _estimate;

    return SheetForm(
      error: _error,
      footer: Row(
        children: [
          if (_loan case final loan?) ...[
            IconButton.outlined(
              tooltip: loan.account.isArchived ? 'Reactivar' : 'Archivar',
              onPressed: _saving ? null : () => unawaited(_toggleArchive()),
              icon: Icon(
                loan.account.isArchived
                    ? Icons.unarchive_outlined
                    : Icons.archive_outlined,
              ),
            ),
            if (loan.paymentCount == 0)
              IconButton.outlined(
                tooltip: 'Eliminar',
                color: theme.colorScheme.error,
                onPressed: _saving ? null : () => unawaited(_delete()),
                icon: const Icon(Icons.delete_outline),
              ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton(
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(_isEditing ? 'Guardar cambios' : 'Crear préstamo'),
            ),
          ),
        ],
      ),
      children: [
        Text(
          _isEditing ? 'Editar préstamo' : 'Nuevo préstamo',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          'De libre inversión, con tasa y cuota fijas.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        if (!_isEditing) ...[
          SegmentedButton<bool>(
            key: const Key('loan-underway'),
            segments: const [
              ButtonSegment(value: false, label: Text('Es nuevo')),
              ButtonSegment(value: true, label: Text('Ya lo estoy pagando')),
            ],
            selected: {_underway},
            showSelectedIcon: false,
            onSelectionChanged: (s) {
              _underway = s.first;
              _update();
            },
          ),
          const SizedBox(height: 16),
        ],
        TextField(
          key: const Key('loan-name'),
          controller: _name,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nombre',
            hintText: 'Préstamo Bancolombia…',
            counterText: '',
          ),
        ),
        // Van en el movimiento del dinero que entró, si lo hay.
        if (_loan == null
            ? !_underway && _depositId != null
            : _loan.disbursementId != null) ...[
          const SizedBox(height: 12),
          AttachmentsSection(
            transactionId: _loan?.disbursementId,
            drafts: _files,
          ),
        ],
        const SizedBox(height: 12),
        LookSection(controller: _look, kind: AccountKind.bankLoan),
        const SizedBox(height: 8),
        LoanMoneyField(
          key: const Key('loan-principal'),
          controller: _principal,
          currency: _currency,
          label: 'Cuánto te prestaron',
          onChanged: (_) => _update(),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('loan-rate'),
          controller: _rate,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [
            MoneyInputFormatter(
              maxDecimals: InterestRate.maxDecimals,
              dotAfter: 1,
            ),
          ],
          decoration: InputDecoration(
            labelText: 'Tasa de interés',
            suffixText: '%',
            helperText: _hasRate
                ? null
                : 'La dice tu contrato. Vacía: sin intereses.',
            suffixIcon: IconButton(
              tooltip: 'Tasas guardadas',
              icon: const Icon(Icons.history),
              onPressed: () => unawaited(_openRates()),
            ),
          ),
          onChanged: (_) => _update(),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<InterestBasis>(
          key: ValueKey('loan-basis-${_basis.name}'),
          borderRadius: BorderRadius.circular(AppRadii.field),
          isExpanded: true,
          initialValue: _basis,
          decoration: const InputDecoration(labelText: 'La tasa es'),
          items: [
            for (final b in InterestBasis.values)
              DropdownMenuItem(value: b, child: Text(b.label)),
          ],
          onChanged: (b) {
            _basis = b ?? _basis;
            _update();
          },
        ),
        const SizedBox(height: 12),
        _number(
          _term,
          key: const Key('loan-term'),
          label: 'Plazo en meses (número de cuotas)',
          hint: '36',
        ),
        const SizedBox(height: 12),
        LoanMoneyField(
          key: const Key('loan-insurance'),
          controller: _insurance,
          currency: _currency,
          label: 'Seguro en cada cuota (opcional)',
          onChanged: (_) => _update(),
        ),
        const SizedBox(height: 12),
        LoanMoneyField(
          key: const Key('loan-installment'),
          controller: _installment,
          currency: _currency,
          label: 'Cuota de cada mes',
          helper: _installmentEdited
              ? [
                  'La que te cobra el banco, con el seguro incluido.',
                  if (_computedInstallment case final m? when !_hasExtras)
                    'Según la tasa serían ${MoneyFormatter.format(m)}.',
                ].join(' ')
              : 'La app la calcula. Si tu banco te cobra otra, escríbela.',
          onChanged: (_) {
            // Vacía se queda vacía mientras escribe otra.
            _installmentEdited = true;
            _update();
          },
        ),
        if (estimate != null) ...[
          const SizedBox(height: 8),
          Text(
            estimate,
            key: const Key('loan-estimate'),
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 16),
        if (_underway) ...[
          _number(
            _paid,
            key: const Key('loan-paid'),
            label: _isEditing
                ? 'Cuotas que habías pagado antes de la app'
                : 'Cuotas que ya pagaste',
            hint: '0',
          ),
          const SizedBox(height: 12),
          LoanMoneyField(
            key: const Key('loan-pending'),
            controller: _pending,
            currency: _currency,
            label: _isEditing
                ? 'Cuánto te faltaba al empezar en la app'
                : 'Cuánto te falta por pagar',
            helper:
                'Solo el capital, sin intereses: la app lo calcula, pero '
                'el valor exacto lo dice tu banco.',
            onChanged: (_) => setState(() => _pendingEdited = true),
          ),
          const SizedBox(height: 16),
        ] else ...[
          _date('Cuándo te lo dieron', _start, (d) {
            _start = d;
            if (!_firstDueEdited) _firstDue = _monthAfter(d);
          }),
          const SizedBox(height: 12),
          if (!_isEditing) ...[
            DropdownButtonFormField<String>(
              key: const Key('loan-deposit'),
              borderRadius: BorderRadius.circular(AppRadii.field),
              isExpanded: true,
              initialValue: _depositId ?? '',
              decoration: const InputDecoration(
                labelText: 'A qué cuenta llegó el dinero',
                helperText:
                    'Sube el saldo de esa cuenta y lo que debes. No cuenta '
                    'como ingreso.',
                helperMaxLines: 3,
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('No registrarlo en una cuenta'),
                ),
                for (final a in accounts)
                  DropdownMenuItem(
                    value: a.id,
                    child: Text(a.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (id) =>
                  setState(() => _depositId = id == '' ? null : id),
            ),
            const SizedBox(height: 16),
          ],
        ],
        _date(
          _isEditing
              ? 'Cuándo vencía la primera cuota en la app'
              : _underway
              ? 'Cuándo vence la próxima cuota'
              : 'Cuándo vence la primera cuota',
          _firstDue,
          (d) {
            _firstDue = d;
            _firstDueEdited = true;
          },
        ),
        Text(
          'Las demás vencen el mismo día de cada mes.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

/// "Agregar préstamo", en Cuentas y en Inicio (D99): el editor y, al
/// guardarlo, el aviso de recordatorios y su pantalla.
Future<void> addLoan(BuildContext context) async {
  final result = await showLoanEditor(context);
  if (result == null || !context.mounted) return;
  await offerNotifications(context);
  if (context.mounted) context.go(Routes.loan(result.id));
}

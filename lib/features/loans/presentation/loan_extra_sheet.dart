import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../attachments/presentation/attachments_section.dart';
import '../../transactions/presentation/transaction_actions.dart';
import 'loan_fields.dart';

/// Abono a capital: dinero de más que va todo a la deuda.
class LoanExtraSheet extends ConsumerStatefulWidget {
  const LoanExtraSheet({required this.loan, this.existing, super.key});

  final Loan loan;

  /// Abono ya hecho que se está corrigiendo.
  final TransactionView? existing;

  @override
  ConsumerState<LoanExtraSheet> createState() => _LoanExtraSheetState();
}

class _LoanExtraSheetState extends ConsumerState<LoanExtraSheet> {
  late final Loan _loan = widget.loan;
  late final LoanPaymentDraft? _was = switch (widget.existing?.toDraft()) {
    final LoanPaymentDraft d => d,
    _ => null,
  };
  late final Currency _currency = Currencies.byCode(_loan.currencyCode);
  late final _amount = loanMoneyController(_was?.amount);
  late final _installment = loanMoneyController(_was?.newInstallment);
  late LocalDate _date = _was?.date ?? ref.today;
  late String? _fromId = _was?.fromAccountId ?? defaultLoanSource(ref, _loan);
  LoanExtraMode _mode = LoanExtraMode.shorterTerm;
  final _files = AttachmentDrafts();
  String? _error;
  bool _saving = false;

  /// Lo que se debe sin contar este abono.
  late final Money _pending =
      _loan.pending + (_was?.amount ?? Money.zero(_currency.code));

  @override
  void dispose() {
    _amount.dispose();
    _installment.dispose();
    _files.dispose();
    super.dispose();
  }

  Money? _parse(TextEditingController c) =>
      MoneyFormatter.tryParse(c.text, _currency);

  Future<void> _save() async {
    final amount = _parse(_amount);
    final was = _was;
    final installment = was?.newInstallment == null
        ? null
        : _parse(_installment);
    final from = _fromId;
    final problem = amount == null || !amount.isPositive
        ? 'Escribe cuánto abonaste.'
        : amount > _pending
        ? 'Debes ${MoneyFormatter.format(_pending)}: no puedes abonar más.'
        : was?.newInstallment != null &&
              (installment == null || !installment.isPositive)
        ? 'Escribe en cuánto quedó la cuota.'
        : from == null
        ? 'Selecciona la cuenta con la que pagas.'
        : null;
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (was != null) {
        await ref
            .read(ledgerRepositoryProvider)
            .update(
              widget.existing!.id,
              LoanPaymentDraft(
                date: _date,
                amount: amount!,
                fromAccountId: from!,
                loanId: _loan.id,
                kind: LoanPaymentKind.extra,
                newInstallment: installment,
                interest: was.interest,
                insurance: was.insurance,
                categoryId: was.categoryId,
                description: was.description,
                // La tarjeta débito es de la cuenta que pagaba.
                debitCardId: from == was.fromAccountId ? was.debitCardId : null,
              ),
            );
      } else {
        final repo = ref.read(loanRepositoryProvider);
        await _files.record(
          ref,
          () => repo.recordExtra(
            LoanExtraInput(
              loanId: _loan.id,
              date: _date,
              amount: amount!,
              fromAccountId: from!,
              mode: _mode,
            ),
          ),
        );
      }
      if (mounted) {
        Navigator.of(context).pop<Object>(
          was == null
              ? 'Abonaste ${MoneyFormatter.format(amount!)}'
              : 'Abono corregido',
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
    try {
      final done = await confirmAndDeleteTransaction(
        context,
        ref,
        widget.existing!,
      );
      if (done && mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  /// "Te ahorras unos $1.200.000 en intereses."
  String _saved(LoanExtraOutcome o) => o.saved.isPositive
      ? 'Te ahorras unos ${MoneyFormatter.format(o.saved)} en intereses'
            '${_loan.terms.insurance.isPositive ? ' y seguro' : ''}.'
      : '';

  /// Qué cambia en las cuotas con [mode].
  String _what(LoanExtraMode mode, LoanExtraOutcome o) {
    final left = _loan.schedule.length;
    final fewer = left - o.schedule.length;
    switch (mode) {
      case LoanExtraMode.shorterTerm when fewer <= 0:
        return 'Misma cuota. Siguen faltando $left, con la última más baja.';
      case LoanExtraMode.shorterTerm:
        final end = DateLabels.monthYear(YearMonth.of(o.schedule.last.dueDate))
            .toLowerCase();
        return 'Misma cuota y '
            '${fewer == 1 ? 'una cuota menos' : '$fewer cuotas menos'}: '
            'terminas en $end.';
      case LoanExtraMode.lowerInstallment:
        return 'Tu cuota baja de '
            '${MoneyFormatter.format(_loan.terms.installment)} a '
            '${MoneyFormatter.format(o.installment)}.';
    }
  }

  /// Qué pasa con cada opción, para comparar antes de elegir.
  List<Widget> _outcomes(ThemeData theme) {
    final amount = _parse(_amount);
    if (amount == null || !amount.isPositive) return const [];
    if (amount > _pending) {
      return [
        Text(
          'Es más de lo que debes: ${MoneyFormatter.format(_pending)}.',
          key: const Key('loan-extra-result'),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.error,
          ),
        ),
      ];
    }
    if (amount == _pending) {
      final o = LoanRules.afterExtra(_loan, amount, _mode);
      return [
        Text(
          'Con esto terminas de pagar. ${_saved(o)}'.trim(),
          key: const Key('loan-extra-result'),
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 4),
        Text(
          'Confirma el valor con tu banco: puede cobrarte los intereses de '
          'los días corridos.',
          style: theme.textTheme.bodySmall,
        ),
      ];
    }
    return [
      Text('¿Qué prefieres?', style: theme.textTheme.labelLarge),
      const SizedBox(height: 4),
      RadioGroup<LoanExtraMode>(
        groupValue: _mode,
        onChanged: (m) => setState(() => _mode = m ?? _mode),
        child: Column(
          children: [
            for (final m in LoanExtraMode.values)
              Builder(
                builder: (context) {
                  final o = LoanRules.afterExtra(_loan, amount, m);
                  return RadioListTile<LoanExtraMode>(
                    key: Key('loan-extra-${m.name}'),
                    contentPadding: EdgeInsets.zero,
                    value: m,
                    title: Text(m.label),
                    subtitle: Text([_what(m, o), _saved(o)].join(' ').trim()),
                  );
                },
              ),
          ],
        ),
      ),
      const SizedBox(height: 4),
      Text(
        'Es un cálculo. Dile a tu banco cuál prefieres: si no, él decide.',
        style: theme.textTheme.bodySmall,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    ref.watch(accountBalancesProvider);
    final outcomes = _was == null ? _outcomes(theme) : const <Widget>[];
    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: _was == null ? 'Registrar abono' : 'Guardar cambios',
        onSave: () => unawaited(_save()),
        onDelete: _was == null ? null : () => unawaited(_delete()),
        busy: _saving,
      ),
      children: [
        Text(
          _was == null ? 'Abonar a ${_loan.name}' : 'Abono a ${_loan.name}',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          'Todo baja tu deuda. No reemplaza la cuota del mes ni cuenta como '
          'gasto.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        MoneyField(
          key: const Key('loan-extra-amount'),
          controller: _amount,
          currency: _currency,
          label: 'Cuánto abonas',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        AttachmentsSection(transactionId: widget.existing?.id, drafts: _files),
        if (outcomes.isNotEmpty) ...[const SizedBox(height: 16), ...outcomes],
        if (_was?.newInstallment != null) ...[
          const SizedBox(height: 12),
          LoanMoneyField(
            key: const Key('loan-extra-installment'),
            controller: _installment,
            currency: _currency,
            label: 'Cuota de cada mes desde el abono',
            onChanged: (_) => setState(() {}),
          ),
        ],
        const SizedBox(height: 16),
        AccountDropdown(
          label: 'Pagado desde',
          value: _fromId,
          options: loanSources(ref, _loan, keep: _was?.fromAccountId),
          onChanged: (id) => setState(() => _fromId = id),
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

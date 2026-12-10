import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../transactions/presentation/transaction_actions.dart';
import 'loan_editor.dart';
import 'loan_fields.dart';

/// Registra el pago de una cuota de [loan].
Future<void> showLoanPaymentSheet(BuildContext context, Loan loan) =>
    _show(context, (_) => LoanPaymentSheet(loan: loan));

/// Edita un movimiento de un préstamo: una cuota pagada, o la entrada del
/// dinero (que se cambia desde el préstamo).
Future<void> showLoanMovement(BuildContext context, TransactionView tx) {
  final loanId = switch (tx.toDraft()) {
    BankLoanDraft(:final loanId) || LoanPaymentDraft(:final loanId) => loanId,
    _ => null,
  };
  return _show(
    context,
    (_) => Consumer(
      builder: (context, ref, _) {
        final loan = ref
            .watch(loansProvider)
            .value
            ?.where((l) => l.id == loanId)
            .firstOrNull;
        if (loan == null) {
          return const SizedBox(
            height: 160,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return tx.type == TransactionType.bankLoan
            ? LoanEditor(existing: loan)
            : LoanPaymentSheet(loan: loan, existing: tx);
      },
    ),
  );
}

Future<void> _show(BuildContext context, WidgetBuilder builder) async {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<Object>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: builder,
  );
  if (result is String) {
    messenger.showSnackBar(
      SnackBar(content: Text(result), duration: const Duration(seconds: 2)),
    );
  }
}

class LoanPaymentSheet extends ConsumerStatefulWidget {
  const LoanPaymentSheet({required this.loan, this.existing, super.key});

  final Loan loan;

  /// Cuota ya pagada que se está corrigiendo.
  final TransactionView? existing;

  @override
  ConsumerState<LoanPaymentSheet> createState() => _LoanPaymentSheetState();
}

class _LoanPaymentSheetState extends ConsumerState<LoanPaymentSheet> {
  late final Loan _loan = widget.loan;
  late final LoanPaymentDraft? _was = switch (widget.existing?.toDraft()) {
    final LoanPaymentDraft d => d,
    _ => null,
  };
  late final LoanInstallment? _next = _was == null ? _loan.next : null;
  late final Currency _currency = Currencies.byCode(_loan.currencyCode);
  late final _amount = _money(_was?.amount ?? _next?.total);
  late final _interest = _money(_was?.interest ?? _next?.interest);
  late final _insurance = _money(_was?.insurance ?? _next?.insurance);
  late LocalDate _date = _was?.date ?? ref.today;
  late String? _fromId = _was?.fromAccountId ?? _defaultSource();
  String? _error;
  bool _saving = false;

  /// Lo que se debe sin contar esta cuota.
  late final Money _pending =
      _loan.pending + (_was?.capital ?? Money.zero(_currency.code));

  static TextEditingController _money(Money? m) => TextEditingController(
    text: m == null || m.isZero
        ? ''
        : MoneyFormatter.format(m, withSymbol: false),
  );

  @override
  void dispose() {
    _amount.dispose();
    _interest.dispose();
    _insurance.dispose();
    super.dispose();
  }

  List<Account> _sources() => [
    for (final b
        in ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
      if (b.account.group == AccountGroup.available &&
          b.account.currencyCode == _currency.code &&
          (!b.account.isArchived || b.account.id == _was?.fromAccountId))
        b.account,
  ];

  /// La cuenta con la que se pagó la última cuota.
  String? _defaultSource() {
    final options = _sources();
    final last =
        (ref.read(transactionsProvider).value ?? const <TransactionView>[])
            .where((t) => t.loanSplit?.loanId == _loan.id)
            .map((t) => t.source?.accountId)
            .firstOrNull;
    return options.any((a) => a.id == last) ? last : options.firstOrNull?.id;
  }

  Money? _parse(TextEditingController c) => c.text.trim().isEmpty
      ? Money.zero(_currency.code)
      : MoneyFormatter.tryParse(c.text, _currency);

  Future<void> _save() async {
    final amount = _parse(_amount);
    final interest = _parse(_interest);
    final insurance = _parse(_insurance);
    final from = _fromId;
    final problem = amount == null || !amount.isPositive
        ? 'Escribe cuánto pagaste.'
        : interest == null || insurance == null
        ? 'Los intereses o el seguro no son un valor válido.'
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
      if (_was case final was?) {
        await ref
            .read(ledgerRepositoryProvider)
            .update(
              widget.existing!.id,
              LoanPaymentDraft(
                date: _date,
                amount: amount!,
                fromAccountId: from!,
                loanId: _loan.id,
                interest: interest!,
                insurance: insurance!,
                categoryId: was.categoryId,
                description: was.description,
                // La tarjeta débito es de la cuenta que pagaba.
                debitCardId: from == was.fromAccountId ? was.debitCardId : null,
              ),
            );
      } else {
        await ref
            .read(loanRepositoryProvider)
            .recordPayment(
              LoanPaymentInput(
                loanId: _loan.id,
                date: _date,
                amount: amount!,
                fromAccountId: from!,
                interest: interest!,
                insurance: insurance!,
              ),
            );
      }
      if (mounted) {
        Navigator.of(context).pop<Object>(
          _was == null
              ? 'Cuota pagada: ${MoneyFormatter.format(amount)}'
              : 'Cuota corregida',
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

  /// Cómo se reparte lo escrito.
  Widget _split(ThemeData theme) {
    final amount = _parse(_amount);
    final interest = _parse(_interest);
    final insurance = _parse(_insurance);
    if (amount == null || interest == null || insurance == null) {
      return const SizedBox.shrink();
    }
    final cost = interest + insurance;
    final capital = amount - cost;
    final left = _pending - capital;
    final text = capital.isNegative
        ? 'Los intereses y el seguro son más que lo que pagas.'
        : left.isNegative
        ? 'Es más de lo que debes: te sobran ${MoneyFormatter.format(-left)}.'
        : '${MoneyFormatter.format(capital)} bajan tu deuda y '
              '${MoneyFormatter.format(cost)} son gasto. Después deberás '
              '${MoneyFormatter.format(left)}.';
    return Text(
      text,
      key: const Key('loan-split'),
      style: theme.textTheme.bodyMedium?.copyWith(
        color: capital.isNegative || left.isNegative
            ? theme.colorScheme.error
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final today = ref.today;
    ref.watch(accountBalancesProvider);
    final sources = _sources();
    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: _was == null ? 'Registrar pago' : 'Guardar cambios',
        onSave: () => unawaited(_save()),
        onDelete: _was == null ? null : () => unawaited(_delete()),
        busy: _saving,
      ),
      children: [
        Text(
          _was == null ? 'Pagar ${_loan.name}' : 'Cuota de ${_loan.name}',
          style: theme.textTheme.titleLarge,
        ),
        if (_next case final next?) ...[
          const SizedBox(height: 4),
          Text(
            next.number <= _loan.terms.termCount
                ? 'Cuota ${next.number} de ${_loan.terms.termCount} · vence '
                      '${DateLabels.short(next.dueDate, today: today)}'
                : 'Lo que falta por pagar',
            style: theme.textTheme.bodyMedium,
          ),
        ],
        const SizedBox(height: 16),
        MoneyField(
          key: const Key('loan-payment-amount'),
          controller: _amount,
          currency: _currency,
          label: 'Cuánto pagas',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        LoanMoneyField(
          key: const Key('loan-payment-interest'),
          controller: _interest,
          currency: _currency,
          label: 'De eso, intereses',
          helper: _was == null
              ? 'Es un cálculo: corrígelo con lo que diga tu extracto.'
              : null,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        LoanMoneyField(
          key: const Key('loan-payment-insurance'),
          controller: _insurance,
          currency: _currency,
          label: 'De eso, seguro',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        _split(theme),
        const SizedBox(height: 16),
        AccountDropdown(
          label: 'Pagado desde',
          value: _fromId,
          options: sources,
          onChanged: (id) => setState(() => _fromId = id),
        ),
        const SizedBox(height: 12),
        DateChip(
          date: _date,
          today: today,
          onChanged: (d) => setState(() => _date = d),
        ),
      ],
    );
  }
}

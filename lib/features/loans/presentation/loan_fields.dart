import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan.dart';

/// Campo con [m] ya escrito (vacío si es cero).
TextEditingController loanMoneyController(Money? m) => TextEditingController(
  text: m == null || m.isZero
      ? ''
      : MoneyFormatter.format(m, withSymbol: false),
);

/// Cuentas con las que se puede pagar [loan]; también [keep], aunque se haya
/// archivado.
List<Account> loanSources(WidgetRef ref, Loan loan, {String? keep}) => [
  for (final b
      in ref.read(accountBalancesProvider).value ?? const <AccountBalance>[])
    if (b.account.group == AccountGroup.available &&
        b.account.currencyCode == loan.currencyCode &&
        (!b.account.isArchived || b.account.id == keep))
      b.account,
];

/// La cuenta con la que se pagó [loan] la última vez.
String? defaultLoanSource(WidgetRef ref, Loan loan) {
  final options = loanSources(ref, loan);
  final last =
      (ref.read(transactionsProvider).value ?? const <TransactionView>[])
          .where((t) => t.loanSplit?.loanId == loan.id)
          .map((t) => t.source?.accountId)
          .firstOrNull;
  return options.any((a) => a.id == last) ? last : options.firstOrNull?.id;
}

/// Campo de dinero de tamaño normal (los formularios de préstamos tienen
/// varios: con la letra grande de `MoneyField` no se distinguirían).
class LoanMoneyField extends StatelessWidget {
  const LoanMoneyField({
    required this.controller,
    required this.currency,
    required this.label,
    required this.onChanged,
    this.helper,
    super.key,
  });

  final TextEditingController controller;
  final Currency currency;
  final String label;
  final String? helper;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    inputFormatters: [MoneyInputFormatter.forCurrency(currency)],
    decoration: InputDecoration(
      labelText: label,
      prefixText: '${currency.symbol} ',
      hintText: '0',
      helperText: helper,
      helperMaxLines: 4,
    ),
    onChanged: onChanged,
  );
}

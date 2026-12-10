import 'package:material_ui/material_ui.dart';

import '../../../core/money/currency.dart';
import '../../../core/money/money_input_formatter.dart';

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

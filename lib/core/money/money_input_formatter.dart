import 'package:flutter/services.dart';

/// Agrupa miles mientras el usuario escribe: `25000` → `25.000`.
///
/// Solo acepta dígitos, una coma decimal (hasta [maxDecimals] dígitos) y,
/// si [allowNegative], un signo menos al inicio. Los puntos que escriba el
/// usuario se ignoran porque los miles se agrupan solos.
class MoneyInputFormatter extends TextInputFormatter {
  MoneyInputFormatter({this.maxDecimals = 2, this.allowNegative = false});

  final int maxDecimals;
  final bool allowNegative;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    if (raw.isEmpty) return newValue;

    final negative = allowNegative && raw.startsWith('-');
    final body = raw.replaceAll(RegExp('[^0-9,]'), '');
    final commaIndex = body.indexOf(',');

    var integer = commaIndex < 0 ? body : body.substring(0, commaIndex);
    String? decimals;
    if (commaIndex >= 0 && maxDecimals > 0) {
      decimals = body.substring(commaIndex + 1).replaceAll(',', '');
      if (decimals.length > maxDecimals) {
        decimals = decimals.substring(0, maxDecimals);
      }
    }

    integer = integer.replaceFirst(RegExp('^0+(?=\\d)'), '');
    if (integer.length > 15) return oldValue; // límite seguro para int64

    final grouped = StringBuffer();
    final first = integer.length % 3;
    for (var i = 0; i < integer.length; i++) {
      if (i > 0 && (i - first) % 3 == 0) grouped.write('.');
      grouped.write(integer[i]);
    }

    final text = [
      if (negative) '-',
      grouped.toString(),
      if (decimals != null) ',$decimals',
    ].join();

    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

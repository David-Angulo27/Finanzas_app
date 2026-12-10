import 'package:flutter/services.dart';

import 'currency.dart';

/// Agrupa miles mientras el usuario escribe: `25000` → `25.000`.
///
/// Solo acepta dígitos, una coma decimal (hasta [maxDecimals] dígitos) y,
/// si [allowNegative], un signo menos al inicio. Los miles se agrupan solos,
/// así que los puntos se ignoran, salvo que [dotAfter] diga otra cosa.
class MoneyInputFormatter extends TextInputFormatter {
  MoneyInputFormatter({
    this.maxDecimals = 2,
    this.allowNegative = false,
    this.dotAfter,
  });

  /// Para un importe en [currency].
  MoneyInputFormatter.forCurrency(
    Currency currency, {
    bool allowNegative = false,
  }) : this(
         maxDecimals: currency.minorUnits,
         allowNegative: allowNegative,
         // En pesos los centavos no se usan: un punto solo puede ser de miles.
         dotAfter: currency.displayDecimals == 0 ? null : 1,
       );

  /// Para una tasa de cambio hacia [quote].
  MoneyInputFormatter.forExchange(Currency quote, {required int maxDecimals})
    : this(
        maxDecimals: maxDecimals,
        // "4.100" pesos: el primer punto es de miles.
        dotAfter: quote.displayDecimals == 0 ? 4 : 1,
      );

  final int maxDecimals;
  final bool allowNegative;

  /// Muchos teclados numéricos solo traen punto. Si se escribe uno cuando ya
  /// hay al menos estas cifras, cuenta como coma decimal; `null` = nunca.
  final int? dotAfter;

  /// El texto con la coma que quiso escribir el usuario, si lo que acaba de
  /// teclear es un punto.
  String _readDot(TextEditingValue old, TextEditingValue now) {
    final raw = now.text;
    final at = now.selection.baseOffset - 1;
    if (dotAfter == null || at < 0 || at >= raw.length) return raw;
    final before = raw.substring(0, at);
    if (before + raw.substring(at + 1) != old.text) return raw;
    final typed = raw[at];
    if (typed == '.' && !old.text.contains(',')) {
      final digits = before.replaceAll(RegExp('[^0-9]'), '').length;
      if (digits >= dotAfter!) return '$before,${raw.substring(at + 1)}';
    }
    return raw;
  }

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final raw = _readDot(oldValue, newValue);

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

    // Al borrar no se tocan los ceros: en "10.500", quien borra el 1 va a
    // escribir otra cifra en su lugar.
    if (newValue.text.length > oldValue.text.length) {
      integer = integer.replaceFirst(RegExp(r'^0+(?=\d)'), '');
      if (integer.isEmpty && decimals != null) integer = '0';
    }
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
      selection: TextSelection.collapsed(
        offset: _caret(raw, newValue.selection.baseOffset, text),
      ),
    );
  }

  static final _meaningful = RegExp('[0-9,-]');

  /// Dónde queda el cursor en [text]: detrás de las mismas cifras que tenía
  /// detrás en [raw], aunque hayan cambiado los puntos de los miles. Así se
  /// puede corregir un número por la mitad.
  static int _caret(String raw, int offset, String text) {
    if (offset < 0 || offset >= raw.length) return text.length;
    int count(String s) => _meaningful.allMatches(s).length;
    // Los ceros de sobra de la izquierda se quitaron (o se puso uno).
    final lead = count(text) - count(raw);
    var left = count(raw.substring(0, offset));
    if (left > 0 && raw.startsWith(RegExp('[0,]'))) left += lead;
    var at = 0;
    while (at < text.length && left > 0) {
      if (_meaningful.hasMatch(text[at])) left--;
      at++;
    }
    return at;
  }
}

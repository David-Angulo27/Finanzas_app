import 'currency.dart';
import 'money.dart';

/// Formatea y lee importes con la convención colombiana:
/// punto para miles y coma para decimales → `$1.250.000` o `US$12,50`.
///
/// Se implementa a mano (sin `NumberFormat`) para que el resultado sea
/// exactamente el mismo en cualquier dispositivo y no dependa de datos de
/// localización; además trabaja solo con enteros.
abstract final class MoneyFormatter {
  static const _group = '.';
  static const _decimal = ',';

  /// `Money(125000000, 'COP')` → `$1.250.000`.
  ///
  /// Si el importe tiene una fracción distinta de cero se muestran todos los
  /// decimales de la moneda aunque normalmente se oculten: nunca se esconde
  /// dinero por redondeo.
  static String format(Money money, {bool withSymbol = true}) {
    final currency = money.currency;
    final factor = currency.minorFactor;
    final absMinor = money.minor.abs();
    final major = absMinor ~/ factor;
    final fraction = absMinor % factor;

    final decimals = fraction == 0
        ? currency.displayDecimals
        : currency.minorUnits;

    final buffer = StringBuffer();
    if (money.isNegative) buffer.write('-');
    if (withSymbol) buffer.write(currency.symbol);
    buffer.write(_groupDigits(major.toString()));
    if (decimals > 0) {
      final fractionText = fraction.toString().padLeft(
        currency.minorUnits,
        '0',
      );
      buffer
        ..write(_decimal)
        ..write(fractionText.substring(0, decimals));
    }
    return buffer.toString();
  }

  /// Importe abreviado para ejes y etiquetas de gráficos (solo para mostrar;
  /// el valor exacto va en el detalle): `$950`, `$85 mil`, `$1,2 M`,
  /// `-$3 M`. Se trunca, no se redondea hacia arriba.
  static String compact(Money money) {
    final currency = money.currency;
    final major = money.minor.abs() ~/ currency.minorFactor;
    final sign = money.isNegative ? '-' : '';
    String oneDecimal(int value, int unit) {
      final whole = value ~/ unit;
      final tenth = value % unit * 10 ~/ unit;
      return whole >= 10 || tenth == 0
          ? _groupDigits(whole.toString())
          : '$whole$_decimal$tenth';
    }

    final String text;
    if (major >= 1000000) {
      text = '${oneDecimal(major, 1000000)} M';
    } else if (major >= 1000) {
      text = '${oneDecimal(major, 1000)} mil';
    } else {
      text = major.toString();
    }
    return '$sign${currency.symbol}$text';
  }

  /// Lee lo que escribe el usuario y devuelve el importe, o `null` si el texto
  /// no es un importe válido. Acepta: `25000`, `25.000`, `$25.000`,
  /// `25.000,50`, `-8.000`.
  ///
  /// Un punto solo se acepta como separador de miles (grupos de 3 dígitos),
  /// así que `25.5` se rechaza en lugar de adivinar si significa 25,5 o 255.
  static Money? tryParse(String input, Currency currency) {
    var text = input.trim().replaceAll(' ', '').replaceAll(' ', '');
    if (text.isEmpty) return null;

    var negative = false;
    if (text.startsWith('-')) {
      negative = true;
      text = text.substring(1);
    }
    if (text.startsWith(currency.symbol)) {
      text = text.substring(currency.symbol.length);
    } else if (text.startsWith(r'$')) {
      text = text.substring(1);
    }
    if (text.isEmpty) return null;

    final parts = text.split(_decimal);
    if (parts.length > 2) return null;
    final integerPart = parts[0];
    final fractionPart = parts.length == 2 ? parts[1] : '';

    if (!_isValidIntegerPart(integerPart)) return null;
    if (fractionPart.length > currency.minorUnits) return null;
    if (fractionPart.isNotEmpty && !_digitsOnly.hasMatch(fractionPart)) {
      return null;
    }

    final digits = integerPart.replaceAll(_group, '');
    final major = int.tryParse(digits);
    if (major == null) return null;
    final fraction = fractionPart.isEmpty
        ? 0
        : int.parse(fractionPart.padRight(currency.minorUnits, '0'));

    final minor = major * currency.minorFactor + fraction;
    return Money(negative ? -minor : minor, currency.code);
  }

  static final _digitsOnly = RegExp(r'^\d+$');
  static final _grouped = RegExp(r'^\d{1,3}(\.\d{3})+$');

  static bool _isValidIntegerPart(String s) {
    if (s.isEmpty) return false;
    if (_digitsOnly.hasMatch(s)) return true;
    return _grouped.hasMatch(s);
  }

  static String _groupDigits(String digits) {
    final buffer = StringBuffer();
    final firstGroup = digits.length % 3;
    for (var i = 0; i < digits.length; i++) {
      if (i > 0 && (i - firstGroup) % 3 == 0) buffer.write(_group);
      buffer.write(digits[i]);
    }
    return buffer.toString();
  }
}

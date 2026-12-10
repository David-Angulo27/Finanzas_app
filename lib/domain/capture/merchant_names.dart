import 'dart:math';

import 'capture_text.dart';

/// Compara nombres de comercios: "RAPPI*REST 123" y "Rappi" son el mismo.
abstract final class MerchantNames {
  /// Pasarelas de pago: en "PAYU*NETFLIX" el comercio va después.
  static const _gateways = {
    'payu', 'dlo', 'dlocal', 'mercadopago', 'mercado pago', 'mp', 'bold', //
    'wompi', 'epayco', 'paypal', 'sumup', 'ebanx', 'kushki', 'sq', 'google',
    'pse',
  };

  static final _company = RegExp(
    r'\b(?:s\.?\s?a\.?\s?s|s\.\s?a|sa|ltda|e\.?\s?u|inc|llc|corp)\b\.?',
  );
  static final _domain = RegExp(r'\.(?:com|co|net|org|app|io)\b');
  static final _symbols = RegExp(r'[^a-z0-9]+');
  static final _code = RegExp(r'^(?:\d+|(?=.*\d{3})[a-z0-9]+)$');
  static const _noise = {
    'suc', 'sucursal', 'sede', 'cod', 'ref', 'nro', 'no', 'col', 'colombia', //
    'www', 'cia',
  };

  /// Forma para comparar: sin `*`, `.com`, `S.A.S`, códigos de sucursal,
  /// mayúsculas ni tildes. Vacía si no queda nada.
  static String normalize(String raw) {
    var text = CaptureText.fold(raw);
    final star = text.indexOf('*');
    if (star >= 0) {
      final before = text.substring(0, star).trim();
      final after = text.substring(star + 1).trim();
      text = before.length < 3 || _gateways.contains(before) ? after : before;
    }
    text = text.replaceAll(_domain, ' ').replaceAll(_company, ' ');
    final all = text.split(_symbols).where((w) => w.isNotEmpty).toList();
    final useful = [
      for (final w in all)
        if (!_noise.contains(w) && !_code.hasMatch(w)) w,
    ];
    return (useful.isEmpty ? all : useful).join(' ');
  }

  /// Desde aquí se consideran el mismo comercio.
  static const same = 80;

  static bool areSame(String a, String b) => similarity(a, b) >= same;

  /// Qué tanto se parecen dos nombres ya normalizados, de 0 a 100.
  static int similarity(String a, String b) {
    if (a.isEmpty || b.isEmpty) return 0;
    final joinedA = a.replaceAll(' ', '');
    final joinedB = b.replaceAll(' ', '');
    if (joinedA == joinedB) return 100;
    final wordsA = a.split(' ').toSet();
    final wordsB = b.split(' ').toSet();
    final (less, more) = wordsA.length <= wordsB.length
        ? (wordsA, wordsB)
        : (wordsB, wordsA);
    if (more.containsAll(less)) {
      return less.any((w) => w.length >= 4) ? 90 : same;
    }
    final (short, long) = joinedA.length <= joinedB.length
        ? (joinedA, joinedB)
        : (joinedB, joinedA);
    if (short.length >= 4 && long.startsWith(short)) return 85;
    return min(_pairs(joinedA, joinedB), same - 1);
  }

  /// Parejas de letras en común (coeficiente de Dice), de 0 a 100.
  static int _pairs(String a, String b) {
    if (a.length < 2 || b.length < 2) return 0;
    List<String> pairs(String s) => [
      for (var i = 0; i < s.length - 1; i++) s.substring(i, i + 2),
    ];
    final left = pairs(a);
    final right = pairs(b);
    final total = left.length + right.length;
    var shared = 0;
    for (final p in left) {
      if (right.remove(p)) shared++;
    }
    return 200 * shared ~/ total;
  }
}

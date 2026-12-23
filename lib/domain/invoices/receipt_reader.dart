import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../core/money/money.dart';
import '../capture/capture.dart';
import '../capture/capture_text.dart';
import '../capture/field_finders.dart';
import '../capture/generic_extractor.dart';

/// Una línea de texto leída de una imagen (D103), con su caja en píxeles.
final class TextLine {
  const TextLine(
    this.text, {
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final int left;
  final int top;
  final int right;
  final int bottom;

  double get _middle => (top + bottom) / 2;
  int get _height => bottom - top;
}

/// De dónde salió lo leído.
enum ReceiptKind {
  /// Un tiquete o una factura de papel sin QR.
  receipt,

  /// Un pantallazo de una transferencia o un pago (Nequi, Daviplata, bancos).
  transfer,
}

/// Lo que se leyó de un recibo o un pantallazo. Lo que no se encontró queda
/// en `null` para que la persona lo escriba.
final class ReceiptRead {
  const ReceiptRead({
    required this.kind,
    this.isIncome = false,
    this.isWithdrawal = false,
    this.wallet,
    this.amount,
    this.date,
    this.nit,
    this.merchant,
  });

  final ReceiptKind kind;

  /// "Recibiste…": entra dinero.
  final bool isIncome;

  /// Un retiro en cajero: el dinero pasa a efectivo, no se gasta.
  final bool isWithdrawal;

  /// La billetera que nombra el comprobante ("Nequi", "Daviplata"), para
  /// sugerir la cuenta.
  final String? wallet;
  final Money? amount;
  final LocalDate? date;

  /// NIT del comercio, solo dígitos.
  final String? nit;

  /// Nombre del comercio o de la persona.
  final String? merchant;
}

abstract final class ReceiptText {
  /// Une en filas las líneas que están a la misma altura (en un tiquete,
  /// "TOTAL" y su valor suelen quedar en columnas distintas), de arriba abajo
  /// y de izquierda a derecha.
  static List<String> rows(List<TextLine> lines) {
    final sorted = [
      for (final l in lines)
        if (l.text.trim().isNotEmpty && l._height > 0) l,
    ]..sort((a, b) => a._middle.compareTo(b._middle));
    final rows = <List<TextLine>>[];
    for (final line in sorted) {
      final row = rows.lastOrNull;
      if (row != null) {
        final first = row.first;
        final tolerance = first._height * 0.6;
        if ((line._middle - first._middle).abs() <= tolerance) {
          row.add(line);
          continue;
        }
      }
      rows.add([line]);
    }
    return [
      for (final row in rows)
        (row..sort((a, b) => a.left.compareTo(b.left)))
            .map((l) => l.text.trim())
            .join('  '),
    ];
  }
}

abstract final class ReceiptReader {
  /// Billeteras y transferencias: se leen como un mensaje del banco.
  static final _wallet = RegExp(
    r'\b(?:nequi|daviplata|enviaste|recibiste|transferiste|te enviaron|'
    r'envio exitoso|transferencia exitosa|transferencia realizada|'
    r'pago exitoso|comprobante de (?:pago|transferencia)|bre-?b|llave)\b',
  );

  /// Un retiro: en un comprobante manda sobre cualquier otra palabra de la
  /// pantalla ("pago", "movimiento"…), que no dice qué pasó.
  static final _withdrawal = RegExp(
    r'\b(?:retiro|retiraste|sacaste|retiro en cajero|retiro sin tarjeta)\b',
  );

  /// Lo que solo tiene un tiquete o una factura de papel.
  static final _receipt = RegExp(
    r'\b(?:nit|subtotal|sub total|iva|factura|tiquete|ticket|caja|cajero|'
    r'regimen|resolucion)\b',
  );

  /// El total que se pagó, de más a menos seguro.
  static final _strongTotal = RegExp(
    r'\b(?:total a pagar|valor total|total factura|total venta|total compra|'
    r'neto a pagar|valor a pagar|total pagado)\b',
  );
  static final _total = RegExp(r'\btotal\b');

  /// Filas con "total" que no son lo pagado.
  static final _notTotal = RegExp(
    r'\b(?:sub\s?total|total\s+(?:iva|impuestos?|items?|articulos|unidades|'
    r'cantidad|descuentos?|ahorro|base|bruto|exento|excluido|gravado|lineas|'
    r'productos|puntos)|efectivo|cambio|vueltas|recibido|propina|'
    r'descuento|ahorr\w*)\b',
  );

  /// Un importe dentro de una fila: con miles marcados, o un número entero o
  /// con dos decimales (no un porcentaje).
  static final _amountToken = RegExp(
    r'(?<![\w.,/:-])(\$\s?)?(\d{1,3}(?:[.,]\d{3})+(?:[.,]\d{1,2})?|'
    r'\d+(?:[.,]\d{1,2})?)(?![\d.,/:%-])',
  );

  static final _nit = RegExp(
    r'\bnit\b\.?\s*(?:no\.?|n\.?o\.?|#|:)?\s*(\d[\d.\s]{4,16}\d)(?:\s*-\s*\d)?',
  );

  /// Lo que no es el nombre del comercio en las primeras líneas.
  static final _notMerchant = RegExp(
    r'\b(?:nit|factura|fecha|hora|tel|telefono|cel|celular|direccion|dir|'
    r'cra|carrera|calle|cl|kr|av|avenida|www|http|regimen|resolucion|caja|'
    r'cajero|pos|ticket|tiquete|bienvenid\w*|gracias|cliente|documento|'
    r'cc|c\.c|responsable|iva|venta|electronica|equivalente)\b|@',
  );

  static const _acronyms = {'sas', 'ltda', 'sa', 'eu', 'eps', 'ips'};

  /// Cuántas filas de arriba pueden tener el nombre del comercio.
  static const _merchantRows = 6;

  /// Lee las [rows] de un recibo o un pantallazo. `null` si no se encontró
  /// nada útil. [now] es el día de hoy (una fecha imposible se ignora).
  static ReceiptRead? read(
    List<String> rows, {
    required Currency main,
    required DateTime now,
  }) {
    final clean = [
      for (final r in rows)
        if (r.trim().isNotEmpty) r.trim(),
    ];
    if (clean.isEmpty) return null;
    final text = clean.join('\n');
    final folded = CaptureText.fold(text);
    final date = _dateOf(text, now);

    final isReceipt = _receipt.hasMatch(folded);
    final withdrawal = _withdrawal.hasMatch(folded) && _nitOf(folded) == null;
    if (withdrawal || (!isReceipt && _wallet.hasMatch(folded))) {
      return _transfer(clean, text, main, now, date, withdrawal: withdrawal);
    }
    final amount = _totalOf(clean, main);
    final nit = _nitOf(folded);
    final merchant = _merchantOf(clean);
    if (amount == null && nit == null) {
      // Sin total ni NIT: quizá un pantallazo de un banco.
      return _transfer(clean, text, main, now, date) ??
          (merchant == null
              ? null
              : ReceiptRead(
                  kind: ReceiptKind.receipt,
                  date: date,
                  merchant: merchant,
                ));
    }
    return ReceiptRead(
      kind: ReceiptKind.receipt,
      amount: amount,
      date: date,
      nit: nit,
      merchant: merchant,
    );
  }

  static ReceiptRead? _transfer(
    List<String> rows,
    String text,
    Currency main,
    DateTime now,
    LocalDate? date, {
    bool withdrawal = false,
  }) {
    final m = GenericExtractor.read(
      RawCapture(source: CaptureSource.manual, text: text, receivedAt: now),
      text,
      main,
      CaptureKeyword.merge(const []),
    );
    if (m == null || m.amount == null) return null;
    final folded = CaptureText.fold(text);
    final isWithdrawal = withdrawal || m.type == DetectedType.withdrawal;
    return ReceiptRead(
      kind: ReceiptKind.transfer,
      isIncome: !isWithdrawal && m.type == DetectedType.income,
      isWithdrawal: isWithdrawal,
      wallet: _walletOf(folded),
      amount: m.amount,
      date: date,
      merchant: isWithdrawal
          ? (folded.contains('cajero') ? 'Retiro en cajero' : 'Retiro')
          : _tidy(_nameAfterLabel(rows) ?? m.merchant),
    );
  }

  static String? _walletOf(String folded) => folded.contains('daviplata')
      ? 'Daviplata'
      : folded.contains('nequi')
      ? 'Nequi'
      : null;

  /// En los comprobantes de Nequi, Daviplata y bancos el nombre va en la fila
  /// después de su etiqueta ("Para", "De", "¿A quién?").
  static final _nameLabel = RegExp(
    r'^(?:para|de|a quien|destinatario|beneficiario|enviado a|enviaste a|'
    r'recibiste de|te envio|pagaste a|comercio|nombre|quien recibe|'
    r'quien envia)$',
  );

  static String? _nameAfterLabel(List<String> rows) {
    for (var i = 0; i + 1 < rows.length; i++) {
      final label = CaptureText.fold(rows[i])
          .replaceAll(RegExp(r'[¿?¡!:.]'), '')
          .replaceAll(RegExp(r's+'), ' ')
          .trim();
      if (!_nameLabel.hasMatch(label)) continue;
      final next = rows[i + 1];
      final f = CaptureText.fold(next);
      final letters = RegExp('[a-z]').allMatches(f).length;
      final digits = RegExp(r'd').allMatches(f).length;
      if (letters >= 3 && digits <= letters / 3 && !f.contains(r'$')) {
        return next;
      }
    }
    return null;
  }

  /// El total: la fila más segura que diga "total" (no subtotal, IVA,
  /// efectivo ni cambio), con su valor en la misma fila o en la siguiente.
  /// Entre filas igual de seguras, la mayor.
  static Money? _totalOf(List<String> rows, Currency main) {
    Money? best;
    var bestRank = 0;
    for (var i = 0; i < rows.length; i++) {
      final f = CaptureText.fold(rows[i]);
      final rank = _strongTotal.hasMatch(f)
          ? 2
          : _total.hasMatch(f) && !_notTotal.hasMatch(f)
          ? 1
          : 0;
      if (rank == 0) continue;
      final amount =
          _lastAmount(rows[i], main) ??
          (i + 1 < rows.length &&
                  !_total.hasMatch(CaptureText.fold(rows[i + 1]))
              ? _lastAmount(rows[i + 1], main)
              : null);
      if (amount == null) continue;
      if (rank > bestRank ||
          (rank == bestRank && best != null && amount.minor > best.minor)) {
        best = amount;
        bestRank = rank;
      }
    }
    return best;
  }

  static Money? _lastAmount(String row, Currency main) {
    Money? last;
    for (final m in _amountToken.allMatches(row)) {
      final token = '${m[1] ?? ''}${m[2]}';
      final money = FieldFinders.parseAmount(token, main);
      if (money != null && money.isPositive) last = money;
    }
    return last;
  }

  static LocalDate? _dateOf(String text, DateTime now) {
    final at = FieldFinders.occurredAt(text, now);
    return identical(at, now) ? null : LocalDate.fromDateTime(at);
  }

  static String? _nitOf(String folded) {
    final m = _nit.firstMatch(folded);
    if (m == null) return null;
    final digits = m[1]!.replaceAll(RegExp(r'\D'), '');
    return digits.length >= 6 && digits.length <= 12 ? digits : null;
  }

  static String? _merchantOf(List<String> rows) {
    for (final row in rows.take(_merchantRows)) {
      final f = CaptureText.fold(row);
      if (_notMerchant.hasMatch(f)) continue;
      final letters = RegExp('[a-z]').allMatches(f).length;
      final digits = RegExp(r'\d').allMatches(f).length;
      if (letters < 3 || digits > letters / 3) continue;
      return _tidy(row);
    }
    return null;
  }

  /// Sin símbolos sueltos y, si viene todo en mayúsculas, con mayúscula
  /// inicial.
  static String? _tidy(String? name) {
    if (name == null) return null;
    var s = name
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'^[^\wÁÉÍÓÚÑáéíóúñ]+|[^\wÁÉÍÓÚÑáéíóúñ.)]+$'), '')
        .trim();
    if (s.isEmpty) return null;
    if (s == s.toUpperCase()) {
      s = s
          .toLowerCase()
          .split(' ')
          .map(
            (w) => w.isEmpty
                ? w
                // Siglas como S.A.S o LTDA siguen en mayúsculas.
                : w.contains('.') || _acronyms.contains(w)
                ? w.toUpperCase()
                : '${w[0].toUpperCase()}${w.substring(1)}',
          )
          .join(' ');
    }
    return s.length > 60 ? s.substring(0, 60).trim() : s;
  }
}

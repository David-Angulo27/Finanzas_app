import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import 'transaction.dart';

/// Criterios del historial: búsqueda de texto combinada con filtros. Todos
/// los criterios se cumplen a la vez (Y); dentro de un mismo criterio basta
/// con que coincida uno (O): "Alimentación o Transporte".
///
/// Se aplica en memoria sobre la lista observada: para el volumen de una
/// persona (miles de movimientos) es instantáneo y no duplica la lógica en
/// SQL. (D30)
final class TransactionFilter {
  const TransactionFilter({
    this.query = '',
    this.from,
    this.to,
    this.types = const {},
    this.categoryIds = const {},
    this.accountIds = const {},
    this.debitCardIds = const {},
    this.currencyCode,
    this.minAmount,
    this.maxAmount,
  });

  /// Texto libre: "restaurante", "bancolombia", "netflix", "45.000".
  final String query;

  /// Rango de fechas, ambos extremos incluidos.
  final LocalDate? from;
  final LocalDate? to;

  final Set<TransactionType> types;
  final Set<String> categoryIds;

  /// Cuentas o tarjetas de crédito que participan (como origen o destino).
  final Set<String> accountIds;
  final Set<String> debitCardIds;
  final String? currencyCode;

  /// Rango de importe (positivo, en la moneda de cada extremo). Solo
  /// coinciden movimientos en esa moneda: no se comparan monedas distintas.
  final Money? minAmount;
  final Money? maxAmount;

  bool get isEmpty => query.trim().isEmpty && activeFilterCount == 0;

  /// Cuántos filtros (sin contar la búsqueda) están activos.
  int get activeFilterCount => [
    from != null || to != null,
    types.isNotEmpty,
    categoryIds.isNotEmpty,
    accountIds.isNotEmpty,
    debitCardIds.isNotEmpty,
    currencyCode != null,
    minAmount != null || maxAmount != null,
  ].where((active) => active).length;

  bool matches(TransactionView tx) {
    if (from != null && tx.date.isBefore(from!)) return false;
    if (to != null && to!.isBefore(tx.date)) return false;
    if (types.isNotEmpty && !types.contains(tx.type)) return false;
    if (categoryIds.isNotEmpty && !categoryIds.contains(tx.categoryId)) {
      return false;
    }
    if (accountIds.isNotEmpty &&
        !tx.lines.any((l) => accountIds.contains(l.accountId))) {
      return false;
    }
    if (debitCardIds.isNotEmpty && !debitCardIds.contains(tx.debitCardId)) {
      return false;
    }
    if (currencyCode != null && tx.currencyCode != currencyCode) return false;
    if (!_inAmountRange(tx.amount)) return false;
    return _matchesQuery(tx);
  }

  List<TransactionView> apply(Iterable<TransactionView> txs) =>
      isEmpty ? txs.toList() : txs.where(matches).toList();

  bool _inAmountRange(Money amount) {
    final min = minAmount;
    final max = maxAmount;
    if (min != null) {
      if (min.currencyCode != amount.currencyCode || amount < min) {
        return false;
      }
    }
    if (max != null) {
      if (max.currencyCode != amount.currencyCode || amount > max) {
        return false;
      }
    }
    return true;
  }

  bool _matchesQuery(TransactionView tx) {
    final words = normalize(query).split(' ').where((w) => w.isNotEmpty);
    if (words.isEmpty) return true;
    final haystack = searchableText(tx);
    return words.every(haystack.contains);
  }

  /// Texto en el que se busca: descripción, categoría, cuentas, tarjeta,
  /// tipo e importe (con y sin puntos: "45.000" y "45000").
  static String searchableText(TransactionView tx) {
    final formatted = MoneyFormatter.format(tx.amount, withSymbol: false);
    return normalize(
      [
        tx.description,
        tx.categoryName,
        tx.type.label,
        tx.debitCardLabel,
        for (final l in tx.lines) l.accountName,
        formatted,
        formatted.replaceAll('.', ''),
      ].whereType<String>().join(' '),
    );
  }

  /// Minúsculas, sin tildes ni espacios repetidos: "Alimentación" y
  /// "alimentacion" son lo mismo al buscar.
  static String normalize(String text) {
    final lower = text.toLowerCase();
    final buffer = StringBuffer();
    for (final rune in lower.runes) {
      final char = String.fromCharCode(rune);
      buffer.write(_accents[char] ?? char);
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static const _accents = {
    'á': 'a',
    'à': 'a',
    'ä': 'a',
    'â': 'a',
    'é': 'e',
    'è': 'e',
    'ë': 'e',
    'ê': 'e',
    'í': 'i',
    'ì': 'i',
    'ï': 'i',
    'î': 'i',
    'ó': 'o',
    'ò': 'o',
    'ö': 'o',
    'ô': 'o',
    'ú': 'u',
    'ù': 'u',
    'ü': 'u',
    'û': 'u',
    'ñ': 'n',
    'ç': 'c',
  };

  TransactionFilter copyWith({
    String? query,
    LocalDate? Function()? from,
    LocalDate? Function()? to,
    Set<TransactionType>? types,
    Set<String>? categoryIds,
    Set<String>? accountIds,
    Set<String>? debitCardIds,
    String? Function()? currencyCode,
    Money? Function()? minAmount,
    Money? Function()? maxAmount,
  }) => TransactionFilter(
    query: query ?? this.query,
    from: from != null ? from() : this.from,
    to: to != null ? to() : this.to,
    types: types ?? this.types,
    categoryIds: categoryIds ?? this.categoryIds,
    accountIds: accountIds ?? this.accountIds,
    debitCardIds: debitCardIds ?? this.debitCardIds,
    currencyCode: currencyCode != null ? currencyCode() : this.currencyCode,
    minAmount: minAmount != null ? minAmount() : this.minAmount,
    maxAmount: maxAmount != null ? maxAmount() : this.maxAmount,
  );

  /// Quita los filtros y conserva la búsqueda.
  TransactionFilter clearFilters() => TransactionFilter(query: query);
}

/// Totales de un conjunto de movimientos, por moneda. Transferencias y pagos
/// de tarjeta no son ingreso ni gasto: no suman.
final class TransactionSummary {
  const TransactionSummary({
    required this.currencyCode,
    required this.income,
    required this.expense,
  });

  final String currencyCode;

  /// Ingresos, positivo.
  final Money income;

  /// Gastos y cargos de tarjeta, positivo.
  final Money expense;

  Money get net => income - expense;

  static List<TransactionSummary> of(Iterable<TransactionView> txs) {
    final income = <String, Money>{};
    final expense = <String, Money>{};
    final order = <String>[];
    for (final tx in txs) {
      final code = tx.currencyCode;
      if (!income.containsKey(code)) {
        order.add(code);
        income[code] = Money.zero(code);
        expense[code] = Money.zero(code);
      }
      // El cuatro por mil (D106) es gasto, también en ingresos y
      // transferencias.
      if (tx.gmf case final gmf?) expense[code] = expense[code]! + gmf;
      switch (tx.type) {
        case TransactionType.income:
          income[code] = income[code]! + tx.amount;
        case TransactionType.expense || TransactionType.cardFee:
          expense[code] = expense[code]! + tx.amount;
        // Una devolución reduce el gasto; no es un ingreso.
        case TransactionType.refund:
          expense[code] = expense[code]! - tx.amount;
        // Solo mi parte es gasto (el resto es lo que me deben o debo).
        // De una cuota de préstamo, solo los intereses y el seguro.
        case TransactionType.sharedExpense || TransactionType.bankLoanPayment:
          expense[code] = expense[code]! - tx.effect;
        case TransactionType.transfer ||
            TransactionType.cardPayment ||
            TransactionType.adjustment ||
            TransactionType.loan ||
            TransactionType.bankLoan ||
            TransactionType.cashAdvance ||
            TransactionType.debtPayment:
          break;
      }
    }
    return [
      for (final code in order)
        TransactionSummary(
          currencyCode: code,
          income: income[code]!,
          expense: expense[code]!,
        ),
    ];
  }
}

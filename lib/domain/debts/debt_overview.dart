import '../../core/money/money.dart';
import '../accounts/account.dart';

/// De qué es cada parte de la deuda (D105).
enum DebtSource {
  cards('Tarjetas de crédito'),
  loans('Préstamos del banco'),
  people('Personas');

  const DebtSource(this.label);

  final String label;
}

/// Una cuenta dentro del desglose, con su importe en positivo.
final class DebtItem {
  const DebtItem(this.account, this.amount);

  final Account account;
  final Money amount;
}

/// Un grupo del desglose: sus cuentas, de la mayor a la menor, y su total.
final class DebtGroup {
  const DebtGroup(this.source, this.items, this.total);

  final DebtSource source;
  final List<DebtItem> items;
  final Money total;
}

/// El desglose de una moneda: lo que se debe y lo que te deben.
final class DebtOverview {
  const DebtOverview({
    required this.currencyCode,
    required this.debt,
    required this.receivable,
  });

  final String currencyCode;
  final List<DebtGroup> debt;
  final List<DebtGroup> receivable;

  Money get debtTotal => _sum(debt);
  Money get receivableTotal => _sum(receivable);

  Money _sum(List<DebtGroup> groups) =>
      groups.fold(Money.zero(currencyCode), (s, g) => s + g.total);
}

/// Desglosa los totales "Deuda" y "Te deben" de Inicio con las mismas reglas
/// que [BalanceCalculator.summarize]: deuda es el saldo negativo de tarjetas,
/// préstamos y deudas con personas; "te deben" son las deudas a tu favor y
/// el saldo a favor de una tarjeta. Las cuentas archivadas siguen contando.
/// Así cada total del desglose es igual al de Inicio.
abstract final class DebtOverviewRules {
  static List<DebtOverview> of(Iterable<AccountBalance> balances) {
    final byCurrency = <String, List<AccountBalance>>{};
    for (final b in balances) {
      byCurrency.putIfAbsent(b.account.currencyCode, () => []).add(b);
    }
    return [
      for (final MapEntry(key: code, value: items) in byCurrency.entries)
        DebtOverview(
          currencyCode: code,
          debt: _groups(code, [
            for (final b in items)
              if (b.account.group == AccountGroup.debt && b.balance.isNegative)
                DebtItem(b.account, -b.balance),
          ]),
          receivable: _groups(code, [
            for (final b in items)
              if (b.account.group == AccountGroup.receivable &&
                      !b.balance.isZero ||
                  b.account.group == AccountGroup.debt && b.balance.isPositive)
                DebtItem(b.account, b.balance),
          ]),
        ),
    ];
  }

  /// La moneda pedida, o un desglose vacío si no tiene nada.
  static DebtOverview forCurrency(
    Iterable<AccountBalance> balances,
    String currencyCode,
  ) =>
      of(balances).where((o) => o.currencyCode == currencyCode).firstOrNull ??
      DebtOverview(
        currencyCode: currencyCode,
        debt: const [],
        receivable: const [],
      );

  static DebtSource sourceOf(AccountKind kind) => switch (kind) {
    AccountKind.creditCard => DebtSource.cards,
    AccountKind.bankLoan => DebtSource.loans,
    _ => DebtSource.people,
  };

  static List<DebtGroup> _groups(String code, List<DebtItem> items) => [
    for (final source in DebtSource.values)
      if ([
            for (final i in items)
              if (sourceOf(i.account.kind) == source) i,
          ]
          case final mine when mine.isNotEmpty)
        DebtGroup(
          source,
          mine..sort(
            (a, b) => switch (b.amount.minor.compareTo(a.amount.minor)) {
              0 => a.account.name.compareTo(b.account.name),
              final c => c,
            },
          ),
          mine.fold(Money.zero(code), (s, i) => s + i.amount),
        ),
  ];
}

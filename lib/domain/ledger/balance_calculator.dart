import '../../core/money/money.dart';
import '../accounts/account.dart';
import 'transaction.dart';

/// Totales de una moneda. Nunca se mezclan monedas.
final class CurrencyTotals {
  const CurrencyTotals({
    required this.currencyCode,
    required this.banks,
    required this.wallets,
    required this.cash,
    required this.debt,
    required this.receivable,
  });

  CurrencyTotals.zero(this.currencyCode)
    : banks = Money.zero(currencyCode),
      wallets = Money.zero(currencyCode),
      cash = Money.zero(currencyCode),
      debt = Money.zero(currencyCode),
      receivable = Money.zero(currencyCode);

  final String currencyCode;

  /// Cuentas bancarias, de ahorros y corrientes.
  final Money banks;

  /// Billeteras digitales (Nequi, Daviplata…).
  final Money wallets;

  /// Efectivo.
  final Money cash;

  /// Dinero disponible: bancos + billeteras + efectivo.
  Money get available => banks + wallets + cash;

  Money of(MoneyBucket bucket) => switch (bucket) {
    MoneyBucket.banks => banks,
    MoneyBucket.wallets => wallets,
    MoneyBucket.cash => cash,
  };

  /// Lo que se debe, como importe positivo (tarjetas, personas).
  final Money debt;

  /// Lo que le deben al usuario, como importe positivo (incluye saldos a
  /// favor en tarjetas).
  final Money receivable;

  /// Disponible + por cobrar − deuda.
  Money get netWorth => available + receivable - debt;
}

/// Cálculo de saldos a partir de las partidas. Es la especificación de
/// referencia: la consulta SQL de la capa de datos debe dar el mismo
/// resultado (las pruebas lo verifican).
abstract final class BalanceCalculator {
  /// Saldo de una cuenta = saldo inicial + suma de sus partidas.
  static Money balanceOf(Account account, Iterable<Entry> entries) {
    var balance = account.openingBalance;
    for (final e in entries) {
      if (e.accountId == account.id) balance += e.amount;
    }
    return balance;
  }

  /// Agrupa saldos en disponible / deuda / por cobrar, por moneda.
  ///
  /// Una tarjeta con saldo −630.000 es una deuda de 630.000; jamás resta ni
  /// suma al dinero disponible. Las cuentas archivadas siguen contando: el
  /// dinero existe aunque la cuenta ya no se use.
  static List<CurrencyTotals> summarize(Iterable<AccountBalance> balances) {
    final byCurrency = <String, List<AccountBalance>>{};
    for (final b in balances) {
      byCurrency.putIfAbsent(b.account.currencyCode, () => []).add(b);
    }

    return [
      for (final MapEntry(key: code, value: items) in byCurrency.entries)
        CurrencyTotals(
          currencyCode: code,
          banks: _bucket(code, items, MoneyBucket.banks),
          wallets: _bucket(code, items, MoneyBucket.wallets),
          cash: _bucket(code, items, MoneyBucket.cash),
          // Una tarjeta pagada de más tiene saldo a favor: no es deuda
          // negativa ni dinero disponible, es dinero que el banco te debe.
          debt: -_sum(code, items, AccountGroup.debt, (m) => m.isNegative),
          receivable:
              _sum(code, items, AccountGroup.receivable) +
              _sum(code, items, AccountGroup.debt, (m) => m.isPositive),
        ),
    ];
  }

  static Money _bucket(
    String code,
    List<AccountBalance> items,
    MoneyBucket bucket,
  ) => items
      .where((b) => b.account.kind.bucket == bucket)
      .fold(Money.zero(code), (sum, b) => sum + b.balance);

  static Money _sum(
    String code,
    List<AccountBalance> items,
    AccountGroup g, [
    bool Function(Money)? where,
  ]) => items
      .where((b) => b.account.group == g && (where?.call(b.balance) ?? true))
      .fold(Money.zero(code), (sum, b) => sum + b.balance);
}

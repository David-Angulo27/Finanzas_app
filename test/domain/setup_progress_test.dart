import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/profile/setup_progress.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AccountBalance account(
    AccountKind kind, {
    int balance = 0,
    String id = 'a',
  }) => AccountBalance(
    Account(
      id: id,
      name: kind.label,
      kind: kind,
      currencyCode: 'COP',
      openingBalance: const Money(0, 'COP'),
      openingDate: LocalDate(2026, 12, 22),
    ),
    Money(balance, 'COP'),
  );

  bool needs(List<AccountBalance> balances, {int movements = 0}) =>
      SetupProgress.needsAccounts(balances: balances, movementCount: movements);

  group('Falta agregar cuentas (D95)', () {
    test('solo el Efectivo en cero y sin movimientos: falta', () {
      expect(needs([account(AccountKind.cash)]), isTrue);
      expect(needs([]), isTrue);
    });

    test('con saldo en el Efectivo ya no se pide', () {
      expect(needs([account(AccountKind.cash, balance: 5000000)]), isFalse);
    });

    test('con cualquier otra cuenta ya no se pide', () {
      for (final kind in [
        AccountKind.bank,
        AccountKind.savings,
        AccountKind.wallet,
        AccountKind.creditCard,
      ]) {
        expect(
          needs([account(AccountKind.cash), account(kind, id: 'b')]),
          isFalse,
          reason: kind.name,
        );
      }
    });

    test('con un movimiento ya no se pide, aunque el saldo vuelva a cero', () {
      expect(needs([account(AccountKind.cash)], movements: 1), isFalse);
    });

    test('las deudas con personas no cuentan como cuentas', () {
      expect(
        needs([
          account(AccountKind.cash),
          account(AccountKind.personReceivable, balance: 10000, id: 'p'),
        ]),
        isTrue,
      );
    });
  });
}

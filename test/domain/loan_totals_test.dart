import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:flutter_test/flutter_test.dart';

/// Total de los préstamos en Inicio (D99).
void main() {
  Loan loan(String name, Money pending) => Loan(
    account: Account(
      id: name,
      name: name,
      kind: AccountKind.bankLoan,
      currencyCode: pending.currencyCode,
      openingBalance: Money.zero(pending.currencyCode),
      openingDate: LocalDate(2026, 1, 1),
    ),
    terms: LoanTerms(
      principal: pending,
      rate: null,
      termCount: 10,
      installment: Money(pending.minor ~/ 10, pending.currencyCode),
      insurance: Money.zero(pending.currencyCode),
      firstDue: LocalDate(2027, 1, 10),
    ),
    pending: pending,
    paidInApp: 0,
    costPaid: Money.zero(pending.currencyCode),
  );

  test('suma lo que falta de los préstamos de la misma moneda', () {
    expect(
      LoanRules.pendingByCurrency([
        loan('Libre inversión', Money.major(1000000, 'COP')),
        loan('Vehículo', Money.major(2500000, 'COP')),
      ]),
      [Money.major(3500000, 'COP')],
    );
  });

  test('monedas distintas nunca se suman', () {
    expect(
      LoanRules.pendingByCurrency([
        loan('Libre inversión', Money.major(1000000, 'COP')),
        loan('Estudio', Money.major(2000, 'USD')),
        loan('Vehículo', Money.major(500000, 'COP')),
      ]),
      [Money.major(1500000, 'COP'), Money.major(2000, 'USD')],
    );
  });

  test('sin préstamos, sin totales', () {
    expect(LoanRules.pendingByCurrency(const []), isEmpty);
  });
}

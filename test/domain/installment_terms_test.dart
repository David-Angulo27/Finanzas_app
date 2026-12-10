import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');

InterestRate monthly(String text) =>
    InterestRate.tryParse(text, InterestBasis.monthly)!;

final throwsDomain = throwsA(isA<DomainException>());

void main() {
  group('Tasa de interés', () {
    test('se guarda como entero y se muestra igual', () {
      final r = monthly('1,85');
      expect(r.ppm, 18500);
      expect(r.label, '1,85 % mensual');
      expect(
        InterestRate.tryParse('25,62', InterestBasis.annual)!.label,
        '25,62 % E.A.',
      );
      for (final bad in ['', '0', '101', '1,12345', 'x']) {
        expect(
          InterestRate.tryParse(bad, InterestBasis.monthly),
          isNull,
          reason: bad,
        );
      }
    });

    test('la efectiva anual no se divide entre 12', () {
      // (1 + 0,268242)^(1/12) − 1 = 2 %
      const r = InterestRate(268242, InterestBasis.annual);
      expect(r.monthlyPpm, 20000);
    });

    test('el interés sale en pesos enteros, o en centavos de dólar', () {
      expect(monthly('1,85').monthlyInterest(cop(1000001)), cop(18500));
      expect(
        monthly('1,85').monthlyInterest(const Money(10001, 'USD')),
        const Money(185, 'USD'),
      );
      expect(
        monthly('1,85').monthlyInterest(const Money(10001, 'EUR')),
        const Money(185, 'EUR'),
      );
    });
  });

  group('Condiciones de una compra a cuotas', () {
    final principals = [for (var i = 0; i < 4; i++) cop(250000)];

    test('tasa cero: ninguna cuota paga intereses', () {
      expect(InstallmentTerms.zero.isZero, isTrue);
      expect(InstallmentTerms.zero.interests(principals), everyElement(cop(0)));
    });

    test('con tasa desde la primera, sobre lo que falta por pagar', () {
      expect(InstallmentTerms(rate: monthly('2')).interests(principals), [
        cop(20000), // 2 % de 1.000.000
        cop(15000),
        cop(10000),
        cop(5000),
      ]);
    });

    test('desde un mes específico: las anteriores quedan a tasa cero', () {
      expect(
        InstallmentTerms(
          rate: monthly('2'),
          fromNumber: 3,
        ).interests(principals),
        [cop(0), cop(0), cop(10000), cop(5000)],
      );
    });

    test('un plan anterior a la app no empieza en la cuota 1', () {
      expect(
        InstallmentTerms(
          rate: monthly('2'),
          fromNumber: 8,
        ).interests(principals, firstNumber: 7),
        [cop(0), cop(15000), cop(10000), cop(5000)],
      );
    });

    test('valida la tasa, la cuota de inicio y la nota', () {
      InstallmentTerms(rate: monthly('2'), fromNumber: 4).validate(4);
      const InstallmentTerms(fromNumber: 99).validate(4);
      for (final bad in [
        InstallmentTerms(rate: monthly('2'), fromNumber: 5),
        InstallmentTerms(rate: monthly('2'), fromNumber: 0),
        const InstallmentTerms(rate: InterestRate(0, InterestBasis.monthly)),
        InstallmentTerms(note: 'x' * 201),
      ]) {
        expect(() => bad.validate(4), throwsDomain);
      }
    });
  });

  test('los intereses del próximo pago no son parte de la deuda', () {
    final today = LocalDate(2026, 12, 1);
    final card = CardSummary(
      account: Account(
        id: 'visa',
        name: 'Visa',
        kind: AccountKind.creditCard,
        currencyCode: 'COP',
        openingBalance: cop(0),
        openingDate: today,
      ),
      details: CardDetails(
        creditLimit: cop(5000000),
        statementDay: 30,
        dueDay: 15,
      ),
      balance: -cop(1000000),
      pendingInstallments: [
        PendingInstallment(
          dueDate: LocalDate(2026, 12, 15),
          principal: cop(500000),
          interest: cop(20000),
        ),
        PendingInstallment(
          dueDate: LocalDate(2027, 1, 15),
          principal: cop(500000),
          interest: cop(10000),
        ),
      ],
    );
    expect(card.debt, cop(1000000));
    expect(card.suggestedPayment(today), cop(500000));
    expect(card.interestDue(today), cop(20000));
  });
}

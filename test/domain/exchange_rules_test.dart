import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/exchange_rate.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/rates/conversion.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
Money usd(int cents) => Money(cents, 'USD');
Money eur(int cents) => Money(cents, 'EUR');

final today = LocalDate(2026, 12, 10);

ExchangeRate rate(String text, [String a = 'USD', String b = 'COP']) =>
    ExchangeRate.tryParse(text, a, b)!;

Account account(
  String id,
  String currency, {
  AccountKind kind = AccountKind.bank,
}) => Account(
  id: id,
  name: id,
  kind: kind,
  currencyCode: currency,
  openingBalance: Money.zero(currency),
  openingDate: today,
);

final accounts = {
  for (final a in [
    account('pesos', 'COP'),
    account('dolares', 'USD'),
    account('euros', 'EUR'),
    account('visa', 'COP', kind: AccountKind.creditCard),
    account('visaUsd', 'USD', kind: AccountKind.creditCard),
    account('ana', 'USD', kind: AccountKind.personReceivable),
  ])
    a.id: a,
};

const food = Category(
  id: 'food',
  name: 'Alimentación',
  kind: CategoryKind.expense,
  emoji: '🍽️',
);

List<(String, Money)> entries(TransactionDraft draft, {Money? pending}) => [
  for (final e in LedgerRules.buildEntries(
    draft,
    accounts: accounts,
    categories: {'food': food},
    debtPending: pending,
  ))
    (e.accountId, e.amount),
];

CurrencyExchange exchange(Money original, String value) => CurrencyExchange(
  original: original,
  rate: rate(value, original.currencyCode),
);

final throwsDomain = throwsA(isA<DomainException>());

void main() {
  group('Tasa de cambio', () {
    test('se expresa siempre como 1 de la moneda que más vale', () {
      for (final r in [rate('4.100'), rate('4.100', 'COP', 'USD')]) {
        expect((r.base, r.quote), ('USD', 'COP'));
        expect(r.label, r'1 USD = $4.100');
      }
      final euro = rate('1,08', 'USD', 'EUR');
      expect(euro.label, r'1 EUR = US$1,08');
    });

    test('convierte en los dos sentidos, sin centavos de peso', () {
      final r = rate('4.117,25');
      expect(r.convert(usd(2000)), cop(82345));
      // 20,35 × 4.117,25 = 83.786,0375
      expect(r.convert(usd(2035)), cop(83786));
      expect(r.convert(cop(82345)), usd(2000));
      expect(r.convert(cop(100000)), usd(2429));
      expect(rate('1,08', 'EUR', 'USD').convert(eur(10000)), usd(10800));
      expect(r.convert(-usd(2000)), -cop(82345));
    });

    test('no convierte una moneda que no es de la pareja', () {
      expect(
        () => rate('4.100').convert(eur(100)),
        throwsA(isA<CurrencyMismatchException>()),
      );
    });

    test('importes enormes no se desbordan', () {
      const big = Money(900000000000000, 'USD'); // 9 billones de dólares
      expect(
        rate('4.100').convert(big),
        const Money(3690000000000000000, 'COP'),
      );
    });

    test('lee y escribe como en Colombia', () {
      expect(rate('4100,5').valueText, '4.100,5');
      expect(rate('4.100,').valueText, '4.100');
      for (final bad in ['', '0', 'abc', '4.10', '1,1234567', '-4100']) {
        expect(ExchangeRate.tryParse(bad, 'USD', 'COP'), isNull, reason: bad);
      }
    });

    test('sale de dos importes y vuelve a dar el mismo total', () {
      for (final (a, b) in [
        (usd(2000), cop(82347)),
        (usd(999), cop(41300)),
        (usd(1), cop(41)),
        (eur(123456), cop(5500123)),
        (usd(500000000), cop(20512345678)),
        (eur(5000), usd(5417)),
      ]) {
        final r = ExchangeRate.between(a, b)!;
        expect(ExchangeRate.between(b, a), r, reason: 'da igual el orden');
        expect(r.matches(a, b), isTrue, reason: '$a = $b');
        expect(r.matches(b, a), isTrue, reason: '$b = $a');
      }
      expect(ExchangeRate.between(usd(0), cop(1)), isNull);
      expect(ExchangeRate.between(cop(5), cop(5)), isNull);
    });
  });

  group('Lo que se escribe en la pantalla', () {
    test('en la moneda de la cuenta no hace falta tasa', () {
      final c = Conversion(main: 'COP');
      expect(c.isNeeded, isFalse);
      // Las de siempre primero y luego todo el catálogo (D93).
      expect(c.options.take(3), ['COP', 'USD', 'EUR']);
      expect(c.options, hasLength(Currencies.all.length));
      expect(c.resolve(cop(25000)), (amount: cop(25000), exchange: null));
    });

    test('un gasto en dólares desde una cuenta en pesos', () {
      final c = Conversion(main: 'COP', chosen: 'USD');
      expect(c.counter, 'COP');
      final r = c.resolve(usd(2000), rate: rate('4.100'));
      expect(r.amount, cop(82000));
      expect(r.exchange, exchange(usd(2000), '4.100'));
      // Si corrige el total, la tasa sale de él.
      final exact = c.resolve(
        usd(2000),
        rate: rate('4.100'),
        total: cop(82347),
      );
      expect(exact.amount, cop(82347));
      expect(exact.exchange!.rate, rate('4.117,35'));
      expect(() => c.resolve(usd(2000)), throwsDomain);
    });

    test('también al revés: pesos desde una cuenta en dólares', () {
      final c = Conversion(main: 'USD', chosen: 'COP');
      final r = c.resolve(cop(41000), rate: rate('4.100'));
      expect(r.amount, usd(1000));
      expect(r.exchange!.original, cop(41000));
      // Tan poco que en dólares da cero.
      expect(() => c.resolve(cop(1), rate: rate('4.100')), throwsDomain);
    });

    test('entre dos cuentas de monedas distintas se puede escribir '
        'cualquiera de las dos', () {
      for (final (chosen, typed) in [('COP', cop(82000)), ('USD', usd(2000))]) {
        final c = Conversion(main: 'COP', other: 'USD', chosen: chosen);
        expect(c.options, ['COP', 'USD']);
        final r = c.resolve(typed, rate: rate('4.100'));
        expect(r.amount, cop(82000));
        expect(r.exchange!.original, usd(2000));
      }
      // Los euros no son de ninguna de las dos.
      expect(
        Conversion(main: 'COP', other: 'USD', chosen: 'EUR').currency,
        'COP',
      );
    });
  });

  group('Partidas', () {
    test('un gasto en dólares baja la cuenta en pesos', () {
      expect(
        entries(
          ExpenseDraft(
            date: today,
            amount: cop(82000),
            accountId: 'pesos',
            categoryId: 'food',
            exchange: exchange(usd(2000), '4.100'),
          ),
        ),
        [('pesos', -cop(82000))],
      );
    });

    test('rechaza una tasa que no cuadra con el importe', () {
      for (final x in [
        exchange(usd(2000), '4.200'),
        CurrencyExchange(original: eur(2000), rate: rate('4.100')),
        CurrencyExchange(original: cop(82000), rate: rate('4.100')),
        CurrencyExchange(original: usd(0), rate: rate('4.100')),
      ]) {
        expect(
          () => entries(
            ExpenseDraft(
              date: today,
              amount: cop(82000),
              accountId: 'pesos',
              categoryId: 'food',
              exchange: x,
            ),
          ),
          throwsDomain,
        );
      }
    });

    test('el importe sigue siendo en la moneda de la cuenta', () {
      expect(
        () => entries(
          ExpenseDraft(
            date: today,
            amount: usd(2000),
            accountId: 'pesos',
            categoryId: 'food',
          ),
        ),
        throwsDomain,
      );
    });

    test('transferir entre monedas: cada cuenta en la suya', () {
      TransferDraft draft([CurrencyExchange? x]) => TransferDraft(
        date: today,
        amount: cop(82000),
        fromAccountId: 'pesos',
        toAccountId: 'dolares',
        exchange: x,
      );
      expect(entries(draft(exchange(usd(2000), '4.100'))), [
        ('pesos', -cop(82000)),
        ('dolares', usd(2000)),
      ]);
      expect(() => entries(draft()), throwsDomain);
      expect(() => entries(draft(exchange(eur(2000), '4.100'))), throwsDomain);
    });

    test('pagar en pesos una tarjeta en dólares', () {
      expect(
        entries(
          CardPaymentDraft(
            date: today,
            amount: cop(205000),
            fromAccountId: 'pesos',
            cardId: 'visaUsd',
            exchange: exchange(usd(5000), '4.100'),
          ),
        ),
        [('pesos', -cop(205000)), ('visaUsd', usd(5000))],
      );
    });

    test('con cuentas en la misma moneda, la otra es solo informativa', () {
      expect(
        entries(
          CardPaymentDraft(
            date: today,
            amount: cop(205000),
            fromAccountId: 'pesos',
            cardId: 'visa',
            exchange: exchange(usd(5000), '4.100'),
          ),
        ),
        [('pesos', -cop(205000)), ('visa', cop(205000))],
      );
    });

    test('prestar y cobrar en otra moneda: la deuda va en la suya', () {
      expect(
        entries(
          LoanDraft(
            date: today,
            amount: cop(410000),
            accountId: 'pesos',
            debtId: 'ana',
            exchange: exchange(usd(10000), '4.100'),
          ),
        ),
        [('pesos', -cop(410000)), ('ana', usd(10000))],
      );
      DebtPaymentDraft pay(int cents, int pesos) => DebtPaymentDraft(
        date: today,
        amount: cop(pesos),
        accountId: 'pesos',
        debtId: 'ana',
        exchange: exchange(usd(cents), '4.200'),
      );
      expect(entries(pay(5000, 210000), pending: usd(10000)), [
        ('pesos', cop(210000)),
        ('ana', -usd(5000)),
      ]);
      // Se compara con lo que se debe en dólares, no con los pesos.
      expect(
        () => entries(pay(10001, 420042), pending: usd(10000)),
        throwsDomain,
      );
    });
  });

  group('Movimiento registrado', () {
    TransactionView transfer() => TransactionView(
      id: 't',
      type: TransactionType.transfer,
      date: today,
      original: usd(2000),
      exchangeMicros: rate('4.100').micros,
      lines: [
        // En cualquier orden.
        TransactionLine(
          accountId: 'dolares',
          accountName: 'Dólares',
          amount: usd(2000),
        ),
        TransactionLine(
          accountId: 'pesos',
          accountName: 'Pesos',
          amount: -cop(82000),
        ),
      ],
    );

    test('una transferencia entre monedas no es ingreso ni gasto', () {
      final t = transfer();
      expect(t.currencyCode, 'COP');
      expect(t.amount, cop(82000));
      expect(t.effect, cop(0));
      expect(t.exchange!.label, r'US$20,00 · 1 USD = $4.100');
      expect(t.amountIn('USD'), usd(2000));
      expect(t.amountIn('EUR'), isNull);
    });

    test('editarla conserva las dos monedas', () {
      final draft = transfer().toDraft();
      expect(entries(draft), [('pesos', -cop(82000)), ('dolares', usd(2000))]);
      // Cambiar solo un importe dejaría el otro sin cuadrar.
      expect(() => draft.withChanges(amount: cop(90000)), throwsDomain);
      expect(
        draft.withChanges(description: 'Ahorro').exchange,
        transfer().exchange,
      );
    });

    test('corregir el importe de un gasto corrige la tasa', () {
      final draft = ExpenseDraft(
        date: today,
        amount: cop(82000),
        accountId: 'pesos',
        categoryId: 'food',
        exchange: exchange(usd(2000), '4.100'),
      ).withChanges(amount: cop(82347));
      expect(draft.exchange, exchange(usd(2000), '4.117,35'));
      expect(entries(draft), [('pesos', -cop(82347))]);
    });
  });

  group('Recurrente en dólares', () {
    final netflix = RecurringRule(
      id: 'r',
      type: TransactionType.expense,
      amount: cop(82000),
      exchange: exchange(usd(2000), '4.100'),
      accountId: 'pesos',
      categoryId: 'food',
      frequency: RecurrenceFrequency.monthly,
      startDate: today,
      nextDate: today,
    );

    test('se registra con su tasa', () {
      final draft = netflix.draftFor(today);
      expect((draft.amount, draft.exchange), (cop(82000), netflix.exchange));
    });

    test('si cobran otra cosa en dólares, se convierte con la misma tasa', () {
      final draft = netflix.draftFor(today, amount: usd(2500));
      expect(draft.amount, cop(102500));
      expect(draft.exchange, exchange(usd(2500), '4.100'));
    });

    test('si cobran otra cosa en pesos, cambia la tasa', () {
      final draft = netflix.draftFor(today, amount: cop(84000));
      expect(draft.amount, cop(84000));
      expect(draft.exchange, exchange(usd(2000), '4.200'));
    });

    test('se compara con el mensaje en la moneda del mensaje', () {
      expect(netflix.scheduledIn('USD'), usd(2000));
      expect(netflix.scheduledIn('COP'), cop(82000));
    });
  });
}

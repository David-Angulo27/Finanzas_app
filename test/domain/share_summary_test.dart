import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:finanzas_app/domain/sharing/share_summary.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int pesos) => Money(pesos * 100, 'COP');

/// Un gasto con todo lo que NO se puede compartir: cuenta, banco, tarjeta
/// débito con sus últimos dígitos, cuotas con nota y pago en otra moneda.
TransactionView expense({
  TransactionType type = TransactionType.expense,
  List<SharedPart>? parts,
  String? description = 'Almuerzo con el equipo',
}) => TransactionView(
  id: 'tx1',
  type: type,
  date: LocalDate(2026, 12, 17),
  description: description,
  categoryId: 'food',
  categoryName: 'Alimentación',
  categoryEmoji: '🍲',
  lines: [
    TransactionLine(
      accountId: 'acc1',
      accountName: 'Bancolombia Ahorros 7788',
      amount: cop(-95500),
    ),
  ],
  debitCardId: 'card1',
  debitCardLabel: 'Neki ••4501',
  original: const Money(2000, 'USD'),
  exchangeMicros: 3486000000,
  attachmentCount: 2,
  sharedParts: parts,
);

const forbidden = [
  'Bancolombia',
  'Ahorros',
  '7788',
  'Neki',
  '4501',
  '••',
  'USD',
  'US\$',
  'acc1',
  'card1',
];

void expectClean(String text) {
  for (final word in forbidden) {
    expect(text, isNot(contains(word)), reason: 'no debe llevar "$word"');
  }
}

Debt debt({List<TransactionView> movements = const []}) => Debt(
  account: Account(
    id: 'debt1',
    name: 'Arreglo del carro',
    kind: AccountKind.personReceivable,
    currencyCode: 'COP',
    openingBalance: cop(0),
    openingDate: LocalDate(2026, 12, 1),
    institution: 'Bancolombia',
    lastDigits: '7788',
  ),
  person: const Person(id: 'p1', name: 'Ana', note: 'vecina del 4501'),
  balance: cop(150000),
  paid: cop(50000),
);

TransactionView payment(String debtId, int pesos, LocalDate date) =>
    TransactionView(
      id: 'pay-$debtId-$pesos',
      type: TransactionType.debtPayment,
      date: date,
      lines: [
        TransactionLine(
          accountId: 'acc1',
          accountName: 'Bancolombia Ahorros 7788',
          amount: cop(pesos),
        ),
        TransactionLine(
          accountId: debtId,
          accountName: 'Arreglo del carro',
          amount: cop(-pesos),
          isPersonDebt: true,
        ),
      ],
    );

void main() {
  group('un movimiento', () {
    test('lleva solo tipo, concepto, categoría, fecha y monto', () {
      final summary = ShareRules.ofTransaction(expense());
      expect(summary, isA<MovementShare>());
      final text = ShareRules.text(summary, const ShareOptions());
      expect(
        text,
        'Resumen Hoymoni\n'
        'Movimiento\n'
        '\n'
        'Tipo: Gasto\n'
        'Concepto: Almuerzo con el equipo\n'
        'Categoría: 🍲 Alimentación\n'
        'Fecha: 17 dic 2026\n'
        'Monto: \$95.500\n'
        '\n'
        'Generado con Hoymoni · No es un comprobante de pago',
      );
      expectClean(text);
    });

    test('la nota se puede ocultar', () {
      final summary = ShareRules.ofTransaction(expense());
      expect(summary.hasNote, isTrue);
      final text = ShareRules.text(
        summary,
        const ShareOptions(showNote: false),
      );
      expect(text, isNot(contains('Almuerzo')));
      expect(text, contains('Monto: \$95.500'));
    });

    test('sin concepto ni categoría, esas filas no salen', () {
      final tx = TransactionView(
        id: 't',
        type: TransactionType.transfer,
        date: LocalDate(2026, 12, 20),
        lines: [
          TransactionLine(
            accountId: 'a',
            accountName: 'Davivienda',
            amount: cop(-20000),
          ),
          TransactionLine(
            accountId: 'b',
            accountName: 'Nequi',
            amount: cop(20000),
          ),
        ],
      );
      final c = ShareRules.ofTransaction(tx).content(const ShareOptions());
      expect(c.rows.map((r) => r.label), ['Tipo', 'Fecha', 'Monto']);
      final text = ShareRules.text(
        ShareRules.ofTransaction(tx),
        const ShareOptions(),
      );
      expect(text, isNot(contains('Davivienda')));
      expect(text, isNot(contains('Nequi')));
    });

    test('un ajuste no se comparte: habla del saldo de una cuenta', () {
      final adj = expense(type: TransactionType.adjustment);
      expect(ShareRules.canShare(adj), isFalse);
      expect(() => ShareRules.ofTransaction(adj), throwsArgumentError);
      expect(ShareRules.canShare(expense()), isTrue);
    });
  });

  group('un gasto compartido', () {
    final tx = expense(
      type: TransactionType.sharedExpense,
      parts: [
        SharedPart(personId: 'p1', personName: 'Ana', share: cop(33334)),
        SharedPart(share: cop(33333), isPayer: true),
        SharedPart(personId: 'p2', personName: 'Luis', share: cop(33333)),
      ],
    );

    test('total, personas y la parte de cada una, la mía primero', () {
      final summary = ShareRules.ofTransaction(tx);
      expect(summary, isA<SharedExpenseShare>());
      final text = ShareRules.text(summary, const ShareOptions());
      expect(text, contains('Gasto compartido'));
      expect(text, contains('Total: \$100.000'));
      expect(text, contains('Personas: 3'));
      expect(
        text,
        contains(
          'A cada uno le toca:\n'
          '• Yo: \$33.333\n'
          '• Ana: \$33.334\n'
          '• Luis: \$33.333',
        ),
      );
      expect(text, isNot(contains('Categoría')));
      expectClean(text);
    });

    test('sin nombres, las demás personas se numeran', () {
      final text = ShareRules.text(
        ShareRules.ofTransaction(tx),
        const ShareOptions(showNames: false, showNote: false),
      );
      expect(text, isNot(contains('Ana')));
      expect(text, isNot(contains('Luis')));
      expect(text, isNot(contains('Almuerzo')));
      expect(text, contains('• Yo: \$33.333'));
      expect(text, contains('• Persona 1: \$33.334'));
      expect(text, contains('• Persona 2: \$33.333'));
    });
  });

  group('una deuda', () {
    final movements = [
      payment('debt1', 30000, LocalDate(2026, 12, 15)),
      payment('debt1', 20000, LocalDate(2026, 12, 5)),
      // De otra deuda: no cuenta.
      payment('debt2', 9000, LocalDate(2026, 12, 6)),
      expense(),
    ];

    test('persona, concepto, monto original, abonos y saldo pendiente', () {
      final summary = ShareRules.ofDebt(debt(), movements);
      final text = ShareRules.text(summary, const ShareOptions());
      expect(
        text,
        'Resumen Hoymoni\n'
        'Deuda\n'
        '\n'
        'Persona: Ana\n'
        'Quién debe: Ana me debe\n'
        'Concepto: Arreglo del carro\n'
        'Monto original: \$200.000\n'
        'Abonado: \$50.000\n'
        'Saldo pendiente: \$150.000\n'
        '\n'
        'Abonos:\n'
        '• 5 dic 2026: \$20.000\n'
        '• 15 dic 2026: \$30.000\n'
        '\n'
        'Generado con Hoymoni · No es un comprobante de pago',
      );
      // Ni la nota de la persona ni la cuenta desde donde se pagó.
      expect(text, isNot(contains('vecina')));
      expectClean(text);
    });

    test('el nombre de la persona y el concepto se pueden ocultar', () {
      final text = ShareRules.text(
        ShareRules.ofDebt(debt(), movements),
        const ShareOptions(showNames: false, showNote: false),
      );
      expect(text, isNot(contains('Ana')));
      expect(text, isNot(contains('carro')));
      expect(text, contains('Quién debe: La otra persona me debe'));
    });

    test('saldada y sin abonos registrados', () {
      final settled = Debt(
        account: debt().account,
        person: debt().person,
        balance: cop(0),
        paid: cop(200000),
      );
      final c = ShareRules.ofDebt(
        settled,
        const [],
      ).content(const ShareOptions());
      expect(c.rows.last, (label: 'Saldo pendiente', value: 'Saldada'));
      expect(c.listTitle, isNull);
      expect(c.list, isEmpty);
    });
  });

  group('una compra a cuotas', () {
    InstallmentPlanView plan({
      String? transactionId = 'tx1',
      int prior = 0,
      bool withInterest = true,
    }) => InstallmentPlanView(
      id: 'plan1',
      cardId: 'card1',
      cardName: 'Visa Bancolombia ••7788',
      purchaseDate: LocalDate(2026, 10, 10),
      total: cop(1200000),
      transactionId: transactionId,
      priorPaidCount: prior,
      terms: withInterest
          ? const InstallmentTerms(
              rate: InterestRate(18500, InterestBasis.monthly),
            )
          : const InstallmentTerms(),
      description: 'Televisor',
      categoryName: 'Compras',
      categoryEmoji: '🛍️',
      installments: [
        for (var n = prior + 1; n <= 12; n++)
          InstallmentView(
            id: 'i$n',
            number: n,
            dueDate: LocalDate(2026 + (8 + n) ~/ 12, (8 + n) % 12 + 1, 15),
            principal: cop(100000),
            interest: withInterest ? cop(1850) : null,
            isPaid: prior == 0 && n <= 3,
          ),
      ],
    );

    test('cuántas cuotas van, cuántas faltan y cuánto falta por pagar', () {
      final text = ShareRules.text(
        ShareRules.ofPlan(plan()),
        const ShareOptions(),
      );
      expect(
        text,
        'Resumen Hoymoni\n'
        'Compra a cuotas\n'
        '\n'
        'Concepto: Televisor\n'
        'Categoría: 🛍️ Compras\n'
        'Fecha de compra: 10 oct 2026\n'
        'Valor de la compra: \$1.200.000\n'
        'Cuotas pagadas: 3 de 12\n'
        'Cuotas que faltan: 9\n'
        'Próxima cuota: \$101.850 · 15 ene 2027\n'
        'Intereses que faltan: unos \$16.650 (estimado)\n'
        'Capital que falta: \$900.000\n'
        '\n'
        'Generado con Hoymoni · No es un comprobante de pago',
      );
      expectClean(text);
      expect(text, isNot(contains('Visa')));
      expect(text, isNot(contains('%')));
    });

    test('anterior a la app: sin fecha ni valor de la compra', () {
      final c = ShareRules.ofPlan(plan(transactionId: null, prior: 4))
          .content(const ShareOptions(showNote: false));
      expect(c.rows.map((r) => r.label), [
        'Categoría',
        'Cuotas pagadas',
        'Cuotas que faltan',
        'Próxima cuota',
        'Intereses que faltan',
        'Capital que falta',
      ]);
      expect(c.rows[1].value, '4 de 12');
      expect(c.rows[2].value, '8');
    });

    test('a tasa cero: sin intereses, "Falta por pagar" es todo', () {
      final c = ShareRules.ofPlan(plan(withInterest: false))
          .content(const ShareOptions(showNote: false));
      expect(
        c.rows.map((r) => r.label),
        isNot(contains('Intereses que faltan')),
      );
      expect(
        c.rows.firstWhere((r) => r.label == 'Próxima cuota').value,
        '\$100.000 · 15 ene 2027',
      );
      expect(c.rows.last, (label: 'Falta por pagar', value: '\$900.000'));
    });
  });

  group('un préstamo de un banco', () {
    Loan loan({int pending = 9000000, bool withInterest = true}) => Loan(
      account: Account(
        id: 'loan1',
        name: 'Libre inversión',
        kind: AccountKind.bankLoan,
        currencyCode: 'COP',
        openingBalance: cop(0),
        openingDate: LocalDate(2026, 8, 1),
        institution: 'Bancolombia',
        lastDigits: '7788',
      ),
      terms: LoanTerms(
        principal: cop(10000000),
        rate: withInterest
            ? const InterestRate(10000, InterestBasis.monthly)
            : null,
        termCount: 36,
        installment: cop(420000),
        insurance: cop(10000),
        firstDue: LocalDate(2027, 1, 15),
        priorPaidCount: 4,
      ),
      pending: cop(pending),
      paidInApp: 1,
      paymentCount: 1,
      costPaid: cop(100000),
    );

    test('monto, cuota, cuántas van, cuántas faltan y saldo', () {
      final text = ShareRules.text(
        ShareRules.ofLoan(loan()),
        const ShareOptions(),
      );
      expect(
        text,
        'Resumen Hoymoni\n'
        'Préstamo\n'
        '\n'
        'Concepto: Libre inversión\n'
        'Monto prestado: \$10.000.000\n'
        'Valor de la cuota: \$420.000\n'
        'Cuotas pagadas: 5 de 36\n'
        'Cuotas que faltan: 31\n'
        'Próxima cuota: \$420.000 · 15 feb 2027\n'
        'Intereses que faltan: unos \$1.212.179 (estimado)\n'
        'Capital que falta: \$9.000.000\n'
        '\n'
        'Generado con Hoymoni · No es un comprobante de pago',
      );
      // Ni el banco ni la tasa.
      expectClean(text);
      expect(text, isNot(contains('%')));
    });

    test('sin intereses: "Saldo pendiente" y sin estimado', () {
      final c = ShareRules.ofLoan(loan(withInterest: false))
          .content(const ShareOptions(showNote: false));
      expect(
        c.rows.map((r) => r.label),
        isNot(contains('Intereses que faltan')),
      );
      expect(c.rows.last, (label: 'Saldo pendiente', value: '\$9.000.000'));
    });

    test('pagado: sin próxima cuota ni valor de la cuota', () {
      final c = ShareRules.ofLoan(loan(pending: 0))
          .content(const ShareOptions(showNote: false));
      expect(c.rows.map((r) => r.label), [
        'Monto prestado',
        'Cuotas pagadas',
        'Cuotas que faltan',
        'Saldo pendiente',
      ]);
      expect(c.rows.last.value, 'Pagado');
    });
  });
}

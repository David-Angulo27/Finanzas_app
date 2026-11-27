import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/import/import_values.dart';
import 'package:finanzas_app/domain/import/transaction_import.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/ledger/transaction_table.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int y, int m, int day) => LocalDate(y, m, day);

Account account(String id, AccountKind kind, {bool archived = false}) =>
    Account(
      id: id,
      name: id[0].toUpperCase() + id.substring(1),
      kind: kind,
      currencyCode: 'COP',
      openingBalance: cop(0),
      openingDate: d(2026, 1, 1),
      isArchived: archived,
    );

const food = Category(
  id: 'food',
  name: 'Alimentación',
  kind: CategoryKind.expense,
  emoji: '🍽️',
);
const otherExpense = Category(
  id: 'other-out',
  name: 'Otros gastos',
  kind: CategoryKind.expense,
  emoji: '📦',
);
const otherIncome = Category(
  id: 'other-in',
  name: 'Otros ingresos',
  kind: CategoryKind.income,
  emoji: '💰',
);
const salary = Category(
  id: 'salary',
  name: 'Trabajo',
  kind: CategoryKind.income,
  emoji: '💼',
);

final accounts = {
  for (final a in [
    account('bancolombia', AccountKind.savings),
    account('efectivo', AccountKind.cash),
    account('visa', AccountKind.creditCard),
    account('vieja', AccountKind.bank, archived: true),
  ])
    a.id: a,
};
const categories = {
  'food': food,
  'other-out': otherExpense,
  'other-in': otherIncome,
  'salary': salary,
};

TransactionView view(
  String id, {
  required LocalDate date,
  required int amount,
  TransactionType type = TransactionType.expense,
  String? description,
  String? category,
  String account = 'bancolombia',
  bool creditCard = false,
  String currency = 'COP',
}) {
  final money = Money.major(amount, currency);
  return TransactionView(
    id: id,
    type: type,
    date: date,
    description: description,
    categoryName: category,
    lines: [
      TransactionLine(
        accountId: account,
        accountName: account,
        amount: type == TransactionType.income ? money : -money,
        isCreditCard: creditCard,
      ),
    ],
  );
}

void main() {
  group('Tabla: orden', () {
    final a = view(
      'a',
      date: d(2026, 11, 3),
      amount: 30000,
      description: 'Zapatos',
    );
    final b = view(
      'b',
      date: d(2026, 11, 1),
      amount: 5000,
      description: 'arepa',
    );
    final c = view(
      'c',
      date: d(2026, 11, 2),
      amount: 120000,
      description: 'Ñame',
    );
    final list = [a, c, b]; // ya viene del más reciente al más antiguo

    List<String> ids(TableSort s) => s.apply(list).map((t) => t.id).toList();

    test('por defecto, más recientes primero; tocar invierte', () {
      expect(ids(TableSort.byDateDesc), ['a', 'c', 'b']);
      expect(ids(TableSort.byDateDesc.toggle(TableColumn.date)), [
        'b',
        'c',
        'a',
      ]);
    });

    test('importe de mayor a menor; texto de la A a la Z sin tildes', () {
      final byAmount = TableSort.byDateDesc.toggle(TableColumn.amount);
      expect(byAmount.ascending, isFalse);
      expect(ids(byAmount), ['c', 'a', 'b']);
      final byText = TableSort.byDateDesc.toggle(TableColumn.description);
      expect(byText.ascending, isTrue);
      expect(ids(byText), ['b', 'c', 'a']); // arepa, Ñame, Zapatos
    });

    test('nunca compara importes de monedas distintas', () {
      final usd = view(
        'usd',
        date: d(2026, 11, 1),
        amount: 10,
        currency: 'USD',
      );
      final sorted = const TableSort(
        TableColumn.amount,
        ascending: true,
      ).apply([a, usd, b]).map((t) => t.id).toList();
      expect(sorted, ['b', 'a', 'usd']); // COP primero, luego USD
    });
  });

  group('Tabla: columnas Cuenta y Tarjeta', () {
    test('compra con tarjeta de crédito: sin cuenta, con tarjeta', () {
      final t = view(
        't',
        date: d(2026, 11, 1),
        amount: 40000,
        account: 'Visa',
        creditCard: true,
      );
      expect(t.accountCell, isNull);
      expect(t.cardCell, 'Visa');
    });

    test('pago con débito: cuenta y tarjeta', () {
      final t = TransactionView(
        id: 't',
        type: TransactionType.expense,
        date: d(2026, 11, 1),
        debitCardLabel: 'Débito ••1234',
        lines: [
          TransactionLine(
            accountId: 'b',
            accountName: 'Bancolombia',
            amount: cop(-25000),
          ),
        ],
      );
      expect(t.accountCell, 'Bancolombia');
      expect(t.cardCell, 'Débito ••1234');
    });
  });

  group('Tabla: edición directa', () {
    final expense = ExpenseDraft(
      date: d(2026, 11, 26),
      amount: cop(25000),
      accountId: 'bancolombia',
      categoryId: 'food',
      description: 'Almuerzo',
      debitCardId: 'd1',
    );

    test('descripción: cambia o se quita', () {
      expect(expense.withChanges(description: 'Cena').description, 'Cena');
      expect(expense.withChanges(description: '').description, '');
    });

    test('cuenta o tarjeta: cambia la cuenta que paga y su tarjeta', () {
      final withCredit =
          expense.withPaymentMethod(accountId: 'visa') as ExpenseDraft;
      expect(withCredit.accountId, 'visa');
      expect(withCredit.debitCardId, isNull);
      expect(withCredit.categoryId, 'food');
    });

    test('tipo: gasto ↔ ingreso con la categoría del tipo nuevo', () {
      final income = expense.withType(
        TransactionType.income,
        categoryId: 'salary',
      );
      expect(income, isA<IncomeDraft>());
      expect((income as IncomeDraft).accountId, 'bancolombia');
      expect(income.amount, cop(25000));
      expect(income.debitCardId, isNull);
    });

    test('tipo: lo demás necesita la edición completa', () {
      expect(
        () => expense.withType(TransactionType.transfer, categoryId: 'food'),
        throwsA(isA<DomainException>()),
      );
      final installments = ExpenseDraft(
        date: d(2026, 11, 26),
        amount: cop(300000),
        accountId: 'visa',
        categoryId: 'food',
        installments: 3,
      );
      expect(
        () =>
            installments.withType(TransactionType.income, categoryId: 'salary'),
        throwsA(isA<DomainException>()),
      );
    });
  });

  group('Importar: valores', () {
    test('fechas en los formatos habituales', () {
      expect(ImportValues.date('26/11/2026'), d(2026, 11, 26));
      expect(ImportValues.date('26-11-26'), d(2026, 11, 26));
      expect(ImportValues.date('2026-11-26'), d(2026, 11, 26));
      expect(ImportValues.date('2026/11/26 08:30'), d(2026, 11, 26));
      expect(ImportValues.date('46352'), d(2026, 11, 26)); // serie de Excel
      expect(
        ImportValues.date('11/26/2026', order: DateOrder.monthDay),
        d(2026, 11, 26),
      );
    });

    test('fechas inválidas no se adivinan', () {
      for (final bad in ['', '31/02/2026', '13/13/2026', 'ayer', '1/1/202']) {
        expect(ImportValues.date(bad), isNull, reason: bad);
      }
    });

    test('importes con símbolos, miles y decimales', () {
      const c = Currencies.cop;
      expect(ImportValues.amount(r'$25.000', c), cop(25000));
      expect(ImportValues.amount('25000', c), cop(25000));
      expect(ImportValues.amount('1.234.567', c), cop(1234567));
      expect(ImportValues.amount('-25.000', c), cop(-25000));
      expect(ImportValues.amount('(25.000)', c), cop(-25000));
      expect(ImportValues.amount('25.000 COP', c), cop(25000));
      expect(ImportValues.amount('25.000-', c), cop(-25000));
      expect(ImportValues.amount('25000,50', c), const Money(2500050, 'COP'));
      expect(ImportValues.amount('25,000.50', c), const Money(2500050, 'COP'));
      expect(ImportValues.amount('12.5', c), const Money(1250, 'COP'));
      // Tres cifras tras el separador = miles (coma o punto).
      expect(ImportValues.amount('12,345', c), cop(12345));
    });

    test('importes inválidos o con más decimales de los permitidos', () {
      const c = Currencies.cop;
      for (final bad in ['', 'abc', '1.2.3', '25.123,456', '1,2,3']) {
        expect(ImportValues.amount(bad, c), isNull, reason: bad);
      }
    });
  });

  group('Importar: columnas', () {
    test('reconoce encabezados de Excel y de extractos', () {
      expect(ImportMapping.guessColumns(['Fecha', 'Concepto', 'Valor']), {
        ImportField.date: 0,
        ImportField.description: 1,
        ImportField.amount: 2,
      });
      expect(
        ImportMapping.guessColumns([
          'FECHA',
          'DESCRIPCIÓN',
          'DÉBITO',
          'CRÉDITO',
        ]),
        {
          ImportField.date: 0,
          ImportField.description: 1,
          ImportField.outflow: 2,
          ImportField.inflow: 3,
        },
      );
      // El formato que exporta la propia app.
      expect(
        ImportMapping.guessColumns([
          'Fecha',
          'Tipo',
          'Categoría',
          'Descripción',
          'Cuenta',
          'Destino',
          'Importe',
        ]),
        {
          ImportField.date: 0,
          ImportField.type: 1,
          ImportField.category: 2,
          ImportField.description: 3,
          ImportField.account: 4,
          ImportField.toAccount: 5,
          ImportField.amount: 6,
        },
      );
    });

    test('dice qué falta', () {
      const m = ImportMapping(columns: {ImportField.date: 0});
      expect(m.missing, hasLength(2));
      final complete = m.copyWith(
        columns: {ImportField.date: 0, ImportField.amount: 1},
        defaultAccountId: () => 'bancolombia',
      );
      expect(complete.missing, isEmpty);
    });
  });

  group('Importar: vista previa', () {
    ImportPlan plan(
      List<List<String>> table,
      ImportMapping mapping, {
      List<TransactionView> existing = const [],
    }) => ImportPlan.build(
      table,
      mapping: mapping,
      accounts: accounts,
      categories: categories,
      existing: existing,
    );

    const simple = ImportMapping(
      columns: {
        ImportField.date: 0,
        ImportField.description: 1,
        ImportField.amount: 2,
      },
      defaultAccountId: 'bancolombia',
      defaultExpenseCategoryId: 'other-out',
      defaultIncomeCategoryId: 'other-in',
    );

    test('| Fecha | Concepto | Valor |: signo = tipo, falta la cuenta → la '
        'elegida', () {
      final p = plan([
        ['Fecha', 'Concepto', 'Valor'],
        ['26/11/2026', 'Almuerzo', '-25.000'],
        ['25/11/2026', 'Pago', '500.000'],
      ], simple);
      expect(p.ready, hasLength(2));
      final expense = p.rows[0].draft! as ExpenseDraft;
      expect(expense.amount, cop(25000));
      expect(expense.accountId, 'bancolombia');
      expect(expense.categoryId, 'other-out');
      expect(expense.description, 'Almuerzo');
      expect(p.rows[0].line, 2); // fila 2 del archivo (la 1 es el encabezado)
      expect(p.rows[1].draft, isA<IncomeDraft>());
      final s = p.summary().single;
      expect(s.expense, cop(25000));
      expect(s.income, cop(500000));
    });

    test('nunca importa en silencio datos inválidos', () {
      final p = plan([
        ['Fecha', 'Concepto', 'Valor'],
        ['31/02/2026', 'Fecha mala', '-1.000'],
        ['26/11/2026', 'Sin valor', ''],
        ['26/11/2026', 'Texto', 'mucho'],
        ['26/11/2026', 'Cero', '0'],
        ['26/11/2026', 'Bien', '-1.000'],
      ], simple);
      expect(p.errors.map((r) => r.line), [2, 3, 4, 5]);
      expect(p.drafts(), hasLength(1));
      expect(p.rows.first.errors.single, contains('31/02/2026'));
    });

    test('débito y crédito en columnas separadas (extracto)', () {
      final p = plan(
        [
          ['Fecha', 'Detalle', 'Débito', 'Crédito'],
          ['26/11/2026', 'Compra', '25.000', ''],
          ['26/11/2026', 'Nómina', '', '2.000.000'],
        ],
        simple.copyWith(
          columns: {
            ImportField.date: 0,
            ImportField.description: 1,
            ImportField.outflow: 2,
            ImportField.inflow: 3,
          },
        ),
      );
      expect(p.rows[0].draft, isA<ExpenseDraft>());
      expect(p.rows[1].draft, isA<IncomeDraft>());
      expect(p.rows[1].draft!.amount, cop(2000000));
    });

    test('con columnas Tipo, Categoría y Cuenta (el formato de la app)', () {
      final p = plan(
        [
          ['Fecha', 'Tipo', 'Categoría', 'Cuenta', 'Destino', 'Importe'],
          [
            '26/11/2026',
            'Gasto',
            '🍽️ alimentacion',
            'bancolombia',
            '',
            '25.000',
          ],
          ['26/11/2026', 'Ingreso', 'Trabajo', 'Bancolombia', '', '100.000'],
          [
            '26/11/2026',
            'Transferencia',
            '',
            'Bancolombia',
            'Efectivo',
            '50.000',
          ],
          ['26/11/2026', 'Gasto', 'Mascotas', 'Bancolombia', '', '10.000'],
          ['26/11/2026', 'Gasto', '', 'Nequi', '', '10.000'],
          [
            '26/11/2026',
            'Pago de tarjeta',
            '',
            'Bancolombia',
            'Visa',
            '10.000',
          ],
          ['26/11/2026', 'Gasto', '', 'Vieja', '', '10.000'],
        ],
        simple.copyWith(
          columns: {
            ImportField.date: 0,
            ImportField.type: 1,
            ImportField.category: 2,
            ImportField.account: 3,
            ImportField.toAccount: 4,
            ImportField.amount: 5,
          },
        ),
      );
      expect((p.rows[0].draft! as ExpenseDraft).categoryId, 'food');
      expect((p.rows[1].draft! as IncomeDraft).categoryId, 'salary');
      final transfer = p.rows[2].draft! as TransferDraft;
      expect(transfer.toAccountId, 'efectivo');
      // Categoría desconocida → la predeterminada, con aviso.
      expect((p.rows[3].draft! as ExpenseDraft).categoryId, 'other-out');
      expect(p.rows[3].warnings.single, contains('Mascotas'));
      // Cuenta inexistente, tipo no importable y cuenta archivada: errores.
      expect(p.rows[4].errors.single, contains('Nequi'));
      expect(p.rows[5].status, ImportRowStatus.error);
      expect(p.rows[6].errors.single, contains('archivada'));
    });

    test('detecta duplicados de lo que ya existe y no los importa por '
        'defecto', () {
      final existing = [
        view(
          'x',
          date: d(2026, 11, 26),
          amount: 25000,
          description: 'ALMUERZO',
        ),
      ];
      final p = plan(
        [
          ['Fecha', 'Concepto', 'Valor'],
          ['26/11/2026', 'Almuerzo', '-25.000'],
          ['26/11/2026', 'Almuerzo', '-30.000'],
        ],
        simple,
        existing: existing,
      );
      expect(p.rows[0].status, ImportRowStatus.duplicate);
      expect(p.rows[1].status, ImportRowStatus.ready);
      expect(p.drafts(), hasLength(1));
      expect(p.drafts(includeDuplicates: true), hasLength(2));
    });

    test('descripción demasiado larga: se recorta con aviso', () {
      final p = plan([
        ['Fecha', 'Concepto', 'Valor'],
        ['26/11/2026', 'x' * 250, '-1.000'],
      ], simple);
      expect(p.rows.single.draft!.description, hasLength(200));
      expect(p.rows.single.warnings.single, contains('recortada'));
    });

    test('sin encabezado: la primera fila también es un dato', () {
      final p = plan([
        ['26/11/2026', 'Almuerzo', '-25.000'],
      ], simple.copyWith(hasHeader: false));
      expect(p.ready, hasLength(1));
    });

    test('regla de signo: todos son gastos', () {
      final p = plan([
        ['Fecha', 'Concepto', 'Valor'],
        ['26/11/2026', 'Almuerzo', '25.000'],
      ], simple.copyWith(signRule: SignRule.allExpenses));
      expect(p.rows.single.draft, isA<ExpenseDraft>());
    });
  });
}

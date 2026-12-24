import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/data/io/transaction_export.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/import/transaction_import.dart';
import 'package:finanzas_app/domain/ledger/balance_calculator.dart';
import 'package:finanzas_app/domain/ledger/gmf.dart';
import 'package:finanzas_app/domain/ledger/ledger_rules.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/ledger/transaction_filter.dart';
import 'package:finanzas_app/domain/reports/reports.dart';
import 'package:finanzas_app/domain/sheets/sheets_export.dart';
import 'package:finanzas_app/domain/today/today_spending.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
Money usd(int major) => Money.major(major, 'USD');

final day = LocalDate(2026, 12, 22);
final dec = YearMonth(2026, 12);

Account account(
  String id,
  AccountKind kind, {
  int opening = 0,
  String currency = 'COP',
}) => Account(
  id: id,
  name: id,
  kind: kind,
  currencyCode: currency,
  openingBalance: Money.major(opening, currency),
  openingDate: day,
);

const market = Category(
  id: 'mercado',
  name: 'Mercado',
  kind: CategoryKind.expense,
  emoji: '🛒',
);
const salary = Category(
  id: 'salario',
  name: 'Salario',
  kind: CategoryKind.income,
  emoji: '💼',
);

final accounts = {
  for (final a in [
    account('banco', AccountKind.bank, opening: 500000),
    account('ahorros', AccountKind.bank),
    account('efectivo', AccountKind.cash, opening: 500000),
    account('visa', AccountKind.creditCard),
    account('dolares', AccountKind.bank, opening: 1000, currency: 'USD'),
  ])
    a.id: a,
};
final categories = {market.id: market, salary.id: salary};

List<Entry> entriesOf(TransactionDraft d) =>
    LedgerRules.buildEntries(d, accounts: accounts, categories: categories);

Money balance(String id, List<Entry> entries) =>
    BalanceCalculator.balanceOf(accounts[id]!, entries);

/// Lo que mostraría la app después de guardar [d]: una vista con sus
/// partidas y el cuatro por mil.
TransactionView viewOf(TransactionDraft d, {String id = 'm'}) =>
    TransactionView(
      id: id,
      type: d.type,
      date: d.date,
      description: d.description,
      categoryId: switch (d) {
        IncomeDraft(:final categoryId) ||
        ExpenseDraft(:final categoryId) => categoryId,
        _ => null,
      },
      categoryName: switch (d) {
        IncomeDraft() => salary.name,
        ExpenseDraft() => market.name,
        _ => null,
      },
      gmf: d.gmf,
      lines: [
        for (final e in entriesOf(d))
          TransactionLine(
            accountId: e.accountId,
            accountName: e.accountId,
            amount: e.amount,
            isCreditCard: accounts[e.accountId]!.kind == AccountKind.creditCard,
          ),
      ],
    );

ExpenseDraft expense(int amount, {int? gmf, String accountId = 'banco'}) =>
    ExpenseDraft(
      date: day,
      amount: cop(amount),
      gmf: gmf == null ? null : cop(gmf),
      accountId: accountId,
      categoryId: market.id,
      description: 'Mercado',
    );

void main() {
  group('El cálculo', () {
    test('es el 0,4 %, redondeado al peso', () {
      expect(Gmf.suggest(cop(100000)), cop(400));
      expect(Gmf.suggest(cop(20000)), cop(80));
      expect(Gmf.suggest(cop(1000)), cop(4));
      // 0,4 % de $1.250 = $5: la mitad sube.
      expect(Gmf.suggest(cop(1250)), cop(5));
      expect(Gmf.suggest(cop(1100)), cop(4));
      expect(Gmf.suggest(cop(100)), const Money.zero('COP'));
    });

    test('solo en pesos colombianos', () {
      expect(Gmf.appliesTo('COP'), isTrue);
      for (final code in ['USD', 'EUR', 'MXN', 'PEN']) {
        expect(Gmf.appliesTo(code), isFalse, reason: code);
      }
    });

    test('al cambiar el importe, se recalcula solo si era el calculado', () {
      expect(Gmf.rescale(cop(400), cop(100000), cop(200000)), cop(800));
      // Lo que escribió la persona (lo que cobró su banco) se respeta.
      expect(Gmf.rescale(cop(350), cop(100000), cop(200000)), cop(350));
      expect(Gmf.rescale(null, cop(100000), cop(200000)), isNull);
    });
  });

  group('Los saldos', () {
    test('gasto con débito: salen \$100.400', () {
      final entries = entriesOf(expense(100000, gmf: 400));
      expect(balance('banco', entries), cop(399600));
    });

    test('gasto sin cuatro por mil: salen \$100.000', () {
      final entries = entriesOf(expense(100000));
      expect(balance('banco', entries), cop(400000));
    });

    test('en efectivo funciona igual', () {
      final entries = entriesOf(
        expense(100000, gmf: 400, accountId: 'efectivo'),
      );
      expect(balance('efectivo', entries), cop(399600));
    });

    test('tarjeta de crédito: la deuda sube \$100.400, una sola vez', () {
      final entries = entriesOf(expense(100000, gmf: 400, accountId: 'visa'));
      expect(entries, hasLength(1));
      expect(balance('visa', entries), cop(-100400));
    });

    test('ingreso: llegan \$99.600', () {
      final entries = entriesOf(
        IncomeDraft(
          date: day,
          amount: cop(100000),
          gmf: cop(400),
          accountId: 'ahorros',
          categoryId: salary.id,
        ),
      );
      expect(balance('ahorros', entries), cop(99600));
    });

    test('transferencia: salen \$100.400 y llegan \$100.000', () {
      final entries = entriesOf(
        TransferDraft(
          date: day,
          amount: cop(100000),
          gmf: cop(400),
          fromAccountId: 'banco',
          toAccountId: 'ahorros',
        ),
      );
      expect(entries, hasLength(2));
      expect(balance('banco', entries), cop(399600));
      expect(balance('ahorros', entries), cop(100000));
      // El patrimonio baja solo por el impuesto.
      final total = BalanceCalculator.summarize([
        for (final a in accounts.values.where((a) => a.currencyCode == 'COP'))
          AccountBalance(a, balance(a.id, entries)),
      ]).single;
      expect(total.available, cop(1000000 - 400));
    });
  });

  group('Las reglas', () {
    void rejects(TransactionDraft d, String text) => expect(
      () => entriesOf(d),
      throwsA(
        isA<DomainException>().having(
          (e) => e.message,
          'message',
          contains(text),
        ),
      ),
    );

    test('no se aplica en otra moneda', () {
      rejects(
        ExpenseDraft(
          date: day,
          amount: usd(100),
          gmf: Money.major(1, 'USD'),
          accountId: 'dolares',
          categoryId: market.id,
        ),
        'pesos colombianos',
      );
    });

    test('no se aplica si se pagó en otra moneda', () {
      rejects(
        ExpenseDraft(
          date: day,
          amount: cop(400000),
          gmf: cop(1600),
          exchange: CurrencyExchange.fromTotals(cop(400000), usd(100)),
          accountId: 'banco',
          categoryId: market.id,
        ),
        'pesos colombianos',
      );
    });

    test('debe ser mayor que cero y menor que el importe', () {
      rejects(expense(100000, gmf: 0), 'mayor que cero');
      rejects(expense(100000, gmf: 100000), 'igual o mayor');
    });
  });

  group('El movimiento guardado', () {
    test('separa el valor original, el impuesto y el total', () {
      final gasto = viewOf(expense(100000, gmf: 400));
      expect(gasto.amount, cop(100000));
      expect(gasto.gmf, cop(400));
      expect(gasto.total, cop(100400));
      expect(gasto.effect, cop(-100400));

      final ingreso = viewOf(
        IncomeDraft(
          date: day,
          amount: cop(100000),
          gmf: cop(400),
          accountId: 'ahorros',
          categoryId: salary.id,
        ),
      );
      expect(ingreso.amount, cop(100000));
      expect(ingreso.total, cop(99600));

      final sinImpuesto = viewOf(expense(100000));
      expect(sinImpuesto.amount, cop(100000));
      expect(sinImpuesto.total, cop(100000));
    });

    test('al editarlo no se duplica', () {
      final draft = expense(100000, gmf: 400);
      final again = viewOf(viewOf(draft).toDraft());
      expect(again.amount, cop(100000));
      expect(again.gmf, cop(400));
      expect(again.total, cop(100400));
      final third = viewOf(again.toDraft());
      expect(third.total, cop(100400));
    });

    test('cambiar solo el importe recalcula el impuesto calculado', () {
      final draft = viewOf(expense(100000, gmf: 400)).toDraft();
      final changed = draft.withChanges(amount: cop(250000));
      expect(changed.gmf, cop(1000));
      final custom = viewOf(expense(100000, gmf: 350))
          .toDraft()
          .withChanges(amount: cop(250000));
      expect(custom.gmf, cop(350));
    });

    test('pasar de gasto a ingreso lo conserva', () {
      final income = expense(
        100000,
        gmf: 400,
      ).withType(TransactionType.income, categoryId: salary.id);
      expect(income.gmf, cop(400));
      expect(balance('banco', entriesOf(income)), cop(599600));
    });
  });

  group('Informes y presupuestos', () {
    final period = ReportPeriod(dec, dec);
    final txs = [
      viewOf(expense(100000, gmf: 400), id: 'gasto'),
      viewOf(expense(20000), id: 'otro'),
      viewOf(
        IncomeDraft(
          date: day,
          amount: cop(100000),
          gmf: cop(400),
          accountId: 'ahorros',
          categoryId: salary.id,
        ),
        id: 'ingreso',
      ),
      viewOf(
        TransferDraft(
          date: day,
          amount: cop(100000),
          gmf: cop(400),
          fromAccountId: 'banco',
          toAccountId: 'ahorros',
        ),
        id: 'transferencia',
      ),
    ];

    test('el impuesto es gasto, una sola vez', () {
      final flow = ReportRules.monthlyFlows(
        txs,
        period: period,
        currencyCode: 'COP',
      ).single;
      expect(flow.income, cop(100000));
      expect(flow.expense, cop(100000 + 400 + 20000 + 400 + 400));
      expect(
        ReportRules.gmfPaid(txs, period: period, currencyCode: 'COP'),
        cop(1200),
      );
    });

    test('por categoría va aparte, en "4×1.000"', () {
      final slices = {
        for (final s in ReportRules.byCategory(
          txs,
          period: period,
          currencyCode: 'COP',
        ))
          s.label: s.amount,
      };
      expect(slices, {'Mercado': cop(120000), Gmf.label: cop(1200)});
      final income = ReportRules.byCategory(
        txs,
        period: period,
        currencyCode: 'COP',
        income: true,
      );
      expect(income.single.amount, cop(100000));
    });

    test('el presupuesto de la categoría cuenta solo el valor original', () {
      expect(
        BudgetRules.spent(
          txs,
          categoryId: market.id,
          currencyCode: 'COP',
          month: dec,
        ),
        cop(120000),
      );
    });

    test('los totales de la lista y de Sheets lo suman al gasto', () {
      final summary = TransactionSummary.of(txs).single;
      expect(summary.income, cop(100000));
      expect(summary.expense, cop(121200));
      final sheets = SheetsExportRules.totals(txs, currency: 'COP');
      expect(sheets.expense, cop(121200));
      expect(
        SheetsExportRules.totals(txs, currency: 'COP', withGmf: false).expense,
        cop(120000),
      );
    });

    test('los gastos de hoy lo nombran en ingresos y transferencias', () {
      final today = TodaySpending.of(txs, day, mainCurrency: 'COP');
      expect(today.totals.single, cop(121200));
      expect(
        today.expenses.where((e) => e.name.startsWith(Gmf.label)),
        hasLength(2),
      );
    });
  });

  group('Exportar e importar', () {
    test('la tabla lleva valor original, 4×1.000 y total', () {
      final rows = TransactionExport.rows([
        viewOf(expense(100000, gmf: 400)),
        viewOf(expense(20000)),
      ]);
      final header = rows.first;
      expect(header[TransactionExport.amountColumn], 'Valor original');
      expect(header[TransactionExport.gmfColumn], Gmf.label);
      expect(header[TransactionExport.totalColumn], 'Total');
      expect(rows[1][TransactionExport.amountColumn], cop(100000));
      expect(rows[1][TransactionExport.gmfColumn], cop(400));
      expect(rows[1][TransactionExport.totalColumn], cop(100400));
      expect(rows[2][TransactionExport.gmfColumn], const Money.zero('COP'));
      expect(rows[2][TransactionExport.totalColumn], cop(20000));
    });

    test('reconoce la columna al importar', () {
      final columns = ImportMapping.guessColumns(
        TransactionExport.header.toList(),
      );
      expect(columns[ImportField.amount], TransactionExport.amountColumn);
      expect(columns[ImportField.gmf], TransactionExport.gmfColumn);
      expect(ImportMapping.guessColumns(['Fecha', 'GMF'])[ImportField.gmf], 1);
    });

    ImportPlan plan(List<List<String>> rows) => ImportPlan.build(
      [
        ['Fecha', 'Tipo', 'Categoría', 'Cuenta', 'Destino', 'Valor', 'GMF'],
        ...rows,
      ],
      mapping: const ImportMapping(
        columns: {
          ImportField.date: 0,
          ImportField.type: 1,
          ImportField.category: 2,
          ImportField.account: 3,
          ImportField.toAccount: 4,
          ImportField.amount: 5,
          ImportField.gmf: 6,
        },
      ),
      accounts: accounts,
      categories: categories,
      existing: const [],
    );

    test('lee el impuesto en pesos y lo ignora en otra moneda', () {
      final result = plan([
        ['22/12/2026', 'Gasto', 'Mercado', 'banco', '', '100.000', '400'],
        ['22/12/2026', 'Gasto', 'Mercado', 'banco', '', '20.000', '0'],
        ['22/12/2026', 'Gasto', 'Mercado', 'dolares', '', '50', '2'],
        [
          '22/12/2026',
          'Transferencia',
          '',
          'banco',
          'ahorros',
          '100.000',
          '400',
        ],
      ]);
      final drafts = result.drafts();
      expect(drafts, hasLength(4));
      expect(drafts[0].gmf, cop(400));
      expect(drafts[1].gmf, isNull);
      expect(drafts[2].gmf, isNull);
      expect(result.rows[2].warnings.single, contains('solo se aplica'));
      expect(drafts[3].gmf, cop(400));
      final summary = result.summary().firstWhere(
        (s) => s.currencyCode == 'COP',
      );
      expect(summary.expense, cop(100000 + 400 + 20000 + 400));
    });

    test('un movimiento ya importado con impuesto se marca como repetido', () {
      final existing = viewOf(expense(100000, gmf: 400));
      final result = ImportPlan.build(
        [
          [
            'Fecha',
            'Tipo',
            'Categoría',
            'Cuenta',
            'Descripción',
            'Valor',
            'GMF',
          ],
          [
            '22/12/2026',
            'Gasto',
            'Mercado',
            'banco',
            'Mercado',
            '100.000',
            '400',
          ],
        ],
        mapping: const ImportMapping(
          columns: {
            ImportField.date: 0,
            ImportField.type: 1,
            ImportField.category: 2,
            ImportField.account: 3,
            ImportField.description: 4,
            ImportField.amount: 5,
            ImportField.gmf: 6,
          },
        ),
        accounts: accounts,
        categories: categories,
        existing: [existing],
      );
      expect(result.rows.single.status, ImportRowStatus.duplicate);
    });
  });
}

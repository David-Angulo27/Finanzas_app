import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_invoice_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/merchant_catalog.dart';
import 'package:finanzas_app/domain/invoices/dian_invoice.dart';
import 'package:finanzas_app/domain/invoices/invoice_repository.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');

final _cufe = 'cd' * 48;

/// Facturas electrónicas de los gastos (D102).
void main() {
  late AppDatabase db;
  late DriftLedgerRepository ledger;
  late DriftInvoiceRepository invoices;
  late String bank;
  late String food;
  final day = LocalDate(2026, 12, 20);

  ExpenseDraft expense([int major = 45900]) => ExpenseDraft(
    date: day,
    amount: cop(major),
    accountId: bank,
    categoryId: food,
    description: 'Mercado',
  );

  DianInvoice invoice({String? cufe}) => DianInvoice(
    number: 'FE1234',
    nit: '900123456',
    total: cop(45900),
    cufe: cufe ?? _cufe,
  );

  setUp(() async {
    db = createTestDatabase();
    ledger = DriftLedgerRepository(db);
    invoices = DriftInvoiceRepository(db);
    bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(100000),
        openingDate: LocalDate(2026, 12, 1),
      ),
    );
    food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
  });

  tearDown(() => db.close());

  test('guarda el gasto y su factura juntos', () async {
    final id = await invoices.recordWith(
      invoice(),
      () => ledger.record(expense()),
    );
    final row = await db.select(db.invoiceTable).getSingle();
    expect(row.transactionId, id);
    expect(row.cufe, _cufe);
    expect(row.nit, '900123456');
    expect(row.number, 'FE1234');
    expect(await invoices.findByCufe(_cufe), (transactionId: id, date: day));
  });

  test('si el gasto no se puede guardar, tampoco la factura', () async {
    // Más de lo que hay en la cuenta (D70).
    await expectLater(
      invoices.recordWith(invoice(), () => ledger.record(expense(500000))),
      throwsA(anything),
    );
    expect(await db.select(db.invoiceTable).get(), isEmpty);
    expect(await ledger.watchTransactions().first, isEmpty);
  });

  test('una factura de un gasto eliminado no cuenta como registrada', () async {
    final id = await invoices.recordWith(
      invoice(),
      () => ledger.record(expense()),
    );
    await ledger.delete(id);
    expect(await invoices.findByCufe(_cufe), isNull);
    // Se conserva para restaurarla con el gasto.
    await ledger.undoDelete(id);
    expect((await invoices.findByCufe(_cufe))?.transactionId, id);
  });

  test('busca el CUFE sin importar mayúsculas', () async {
    await invoices.recordWith(invoice(), () => ledger.record(expense()));
    expect(await invoices.findByCufe(_cufe.toUpperCase()), isNotNull);
    expect(await invoices.findByCufe('ef' * 48), isNull);
  });

  test('sin CUFE también se guarda (QR sin enlace)', () async {
    await invoices.recordWith(
      DianInvoice(nit: '900123456', total: cop(45900)),
      () => ledger.record(expense()),
    );
    final row = await db.select(db.invoiceTable).getSingle();
    expect(row.cufe, isNull);
    expect(row.nit, '900123456');
  });

  test(
    'las reglas de un NIT no se confunden con los comercios de un SMS',
    () async {
      final settings = DriftCaptureSettingsRepository(db);
      await settings.saveMerchantRule(
        MerchantRule(
          merchantKey: InvoiceRules.ruleKey('900123456'),
          name: 'Supermercado Barrio',
          categoryId: food,
        ),
      );
      final rules = await settings.watchMerchantRules().first;
      expect(
        MerchantRule.find(rules, InvoiceRules.ruleKey('900123456'))?.name,
        'Supermercado Barrio',
      );
      expect(MerchantRule.find(rules, 'supermercado barrio'), isNull);
      expect(MerchantRule.find(rules, '900123456'), isNull);
    },
  );
}

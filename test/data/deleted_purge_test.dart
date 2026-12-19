import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/deleted_purge.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_attachment_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_reconciliation_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/attachments/attachment.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/reconciliation/reconciliation.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

/// Lo eliminado se borra de verdad a los 30 días (D76).
void main() {
  Money cop(int major) => Money.major(major, 'COP');
  final today = LocalDate(2026, 11, 26);
  late AppDatabase db;
  late Directory dir;
  late DriftLedgerRepository ledger;
  late DriftAccountRepository accounts;
  late DriftAttachmentRepository attachments;
  late DeletedPurge purge;
  late String bank;
  late String shopping;

  setUp(() async {
    db = createTestDatabase();
    dir = await Directory.systemTemp.createTemp('purga');
    ledger = DriftLedgerRepository(db);
    accounts = DriftAccountRepository(db);
    attachments = DriftAttachmentRepository(db, () async => dir);
    purge = DeletedPurge(db, () async => dir);
    bank = await accounts.create(
      AccountInput(
        name: 'Banco',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(100000),
        openingDate: today,
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    shopping = cats.firstWhere((c) => c.name == 'Compras').id;
  });

  tearDown(() async {
    await db.close();
    await dir.delete(recursive: true);
  });

  Future<String> spend(int amount) => ledger.record(
    ExpenseDraft(
      date: today,
      amount: cop(amount),
      accountId: bank,
      categoryId: shopping,
    ),
  );
  Future<int> count(String table) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $table').getSingle())
          .read<int>('n');
  Future<Money> balance() async => (await accounts.watchBalances().first)
      .firstWhere((b) => b.account.id == bank)
      .balance;
  DateTime after(int days) => DateTime.now().add(Duration(days: days));

  test('a los 30 días no queda la fila, ni sus partidas, ni la foto', () async {
    final kept = await spend(1000);
    final gone = await spend(30000);
    for (final id in [kept, gone]) {
      await attachments.add(
        id,
        AttachmentFile(
          name: 'factura.jpg',
          mimeType: AttachmentRules.jpeg,
          bytes: List.filled(64, 7),
        ),
      );
    }
    await ledger.delete(gone);
    final before = await balance();

    expect(await purge.run(after(29)), 0);
    expect(await count('transactions'), 2);

    expect(await purge.run(after(31)), 1);
    expect(await count('transactions'), 1);
    expect(await count('attachments'), 1);
    expect(dir.listSync(), hasLength(1));
    expect(
      (await db.select(db.entryTable).get()).map((e) => e.transactionId),
      everyElement(kept),
    );
    expect(await balance(), before);
    expect(await purge.run(after(31)), 0);
  });

  test('una devolución y su gasto se borran juntos', () async {
    final expense = await spend(20000);
    final refund = await ledger.record(
      RefundDraft(
        date: today,
        amount: cop(5000),
        accountId: bank,
        originalId: expense,
      ),
    );
    await ledger.delete(refund);
    await ledger.delete(expense);
    // La devolución se eliminó después: el gasto la espera.
    await (db.update(db.transactionTable)..where((t) => t.id.equals(refund)))
        .write(TransactionTableCompanion(deletedAt: Value(after(10))));
    expect(await purge.run(after(31)), 0);
    expect(await purge.run(after(41)), 2);
    expect(await count('transactions'), 0);
  });

  test('una conciliación recuerda que su ajuste se eliminó', () async {
    final reconciliations = DriftReconciliationRepository(db, ledger);
    final done = await reconciliations.reconcile(
      ReconciliationInput(
        accountId: bank,
        date: today,
        realBalance: cop(90000),
        reason: 'Prueba',
      ),
    );
    await ledger.delete(done.adjustmentId!);
    expect(
      (await reconciliations.watchAll().first).single.adjustmentDeleted,
      isTrue,
    );
    await purge.run(after(31));
    final last = (await reconciliations.watchAll().first).single;
    expect((last.adjustmentId, last.adjustmentDeleted), (null, true));
  });
}

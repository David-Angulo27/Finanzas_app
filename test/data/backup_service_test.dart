import 'dart:io';

import 'package:drift/native.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/backup/backup_service.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late Directory dir;

  setUp(() {
    db = createTestDatabase();
    dir = Directory.systemTemp.createTempSync('finanzas_backup_test');
  });

  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test(
    'la copia contiene todos los datos y relaciones, y se puede abrir',
    () async {
      final accounts = DriftAccountRepository(db);
      final efectivo = (await accounts.watchBalances().first).single.account.id;
      final food = (await DriftCategoryRepository(
        db,
      ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
      await DriftLedgerRepository(db).record(
        ExpenseDraft(
          date: LocalDate(2026, 11, 26),
          amount: Money.major(8000, 'COP'),
          accountId: efectivo,
          categoryId: food,
          description: 'Café',
        ),
      );

      final service = BackupService(
        db,
        FixedClock(DateTime(2026, 11, 26, 9, 5, 7)),
      );
      final file = await service.createBackup(dir);
      expect(file.path, endsWith('finanzas-respaldo-20261126-090507.sqlite'));
      expect(file.existsSync(), isTrue);

      final restored = AppDatabase(NativeDatabase(file));
      addTearDown(restored.close);
      final txs = await DriftLedgerRepository(restored)
          .watchTransactions()
          .first;
      expect(txs.single.description, 'Café');
      expect(txs.single.categoryName, 'Alimentación');
      final balance = (await DriftAccountRepository(
        restored,
      ).watchBalances().first).single;
      expect(balance.balance, Money.major(-8000, 'COP'));
    },
  );
}

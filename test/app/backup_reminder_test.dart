import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

void main() {
  final now = DateTime(2026, 12, 1, 10);
  final reminder = find.byKey(const Key('home-backup-reminder'));
  late AppDatabase db;
  late MemorySecureStore store;
  late Directory root;

  setUp(() {
    db = createTestDatabase();
    store = MemorySecureStore();
    root = Directory.systemTemp.createTempSync('finanzas_reminder');
  });
  tearDown(() async {
    await db.close();
    root.deleteSync(recursive: true);
  });

  /// Recorrido ya hecho y [count] gastos registrados.
  Future<void> seed(int count) async {
    await db
        .update(db.userProfileTable)
        .write(
          const UserProfileTableCompanion(onboardingCompleted: Value(true)),
        );
    final account = (await DriftAccountRepository(
      db,
    ).watchBalances().first).first.account.id;
    final food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
    await fundCash(db);
    await DriftLedgerRepository(db).recordAll([
      for (var i = 0; i < count; i++)
        ExpenseDraft(
          date: LocalDate(2026, 11, 20),
          amount: Money.major(5000, 'COP'),
          accountId: account,
          categoryId: food,
          description: 'Gasto $i',
        ),
    ]);
  }

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(store: store),
          clockProvider.overrideWithValue(FixedClock(now)),
          // La pantalla de copias consulta las carpetas de la app.
          appPathsProvider.overrideWithValue(
            AppPaths(
              databaseFile: () async => File('${root.path}/finanzas.sqlite'),
              attachmentsDirectory: () async =>
                  Directory('${root.path}/comprobantes'),
              workDirectory: () async => Directory('${root.path}/respaldos'),
              exportDirectory: () async => Directory('${root.path}/cache'),
            ),
          ),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await settleBackgroundTasks(tester);
  }

  testWidgets('con 10 movimientos y ninguna copia, Inicio la pide; "Más '
      'tarde" la oculta 7 días', (tester) async {
    await tester.runAsync(() => seed(10));
    await pumpApp(tester);
    expect(reminder, findsOneWidget);
    expect(find.textContaining('solo están en este teléfono'), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-backup-later')));
    await settleBackgroundTasks(tester);
    expect(reminder, findsNothing);
    final snoozed = await tester.runAsync(
      () => SecurityRepository(store).backupReminderSnoozedUntil(),
    );
    expect(snoozed, now.add(const Duration(days: 7)));
  });

  testWidgets('con pocos movimientos todavía no la pide', (tester) async {
    await tester.runAsync(() => seed(9));
    await pumpApp(tester);
    expect(find.text('Hola'), findsOneWidget);
    expect(reminder, findsNothing);
  });

  testWidgets('una copia vieja se recuerda y "Hacer copia" abre las copias', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await seed(3);
      await SecurityRepository(store)
          .setLastBackupAt(now.subtract(const Duration(days: 45)));
    });
    await pumpApp(tester);
    expect(find.textContaining('Tu última copia es del'), findsOneWidget);

    await tester.tap(find.byKey(const Key('home-backup-now')));
    await settleBackgroundTasks(tester);
    expect(find.byKey(const Key('backup-create')), findsOneWidget);
  });
}

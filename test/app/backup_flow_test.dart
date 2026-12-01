import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/backup/backup_exchange.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/security/presentation/brand_intro.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';

/// "Compartir" y selector simulados.
final class FakeBackupExchange implements BackupExchange {
  File? shared;
  File? toPick;

  @override
  Future<void> share(File file) async => shared = file;

  @override
  Future<File?> pick() async => toPick;
}

AppDatabase openFile(File file) => AppDatabase(
  DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true),
);

void main() {
  late Directory root;
  late File dbFile;
  late AppPaths paths;
  late FakeBackupExchange exchange;

  Future<void> record(AppDatabase db, String description, int amount) async {
    final account = (await DriftAccountRepository(
      db,
    ).watchBalances().first).first.account.id;
    final food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
    await DriftLedgerRepository(db).record(
      ExpenseDraft(
        date: LocalDate(2026, 11, 28),
        amount: Money.major(amount, 'COP'),
        accountId: account,
        categoryId: food,
        description: description,
      ),
    );
  }

  Future<List<String>> descriptions(AppDatabase db) async => [
    for (final t in await DriftLedgerRepository(db).watchTransactions().first)
      t.description ?? '',
  ];

  setUp(() async {
    root = Directory.systemTemp.createTempSync('finanzas_backup_flow');
    dbFile = File(p.join(root.path, 'docs', 'finanzas.sqlite'));
    await dbFile.parent.create(recursive: true);
    paths = AppPaths(
      databaseFile: () async => dbFile,
      attachmentsDirectory: () async =>
          Directory(p.join(root.path, 'support', 'comprobantes')),
      workDirectory: () async =>
          Directory(p.join(root.path, 'support', 'respaldos')),
      exportDirectory: () async => Directory(p.join(root.path, 'cache')),
    );
    exchange = FakeBackupExchange();
    final db = openFile(dbFile);
    await record(db, 'Café', 8000);
    await db.close();
  });

  tearDown(() async {
    // Windows puede tardar en soltar el archivo de la base de datos.
    for (var i = 0; i < 5 && root.existsSync(); i++) {
      try {
        root.deleteSync(recursive: true);
      } on FileSystemException {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
    }
  });

  /// Deja avanzar el trabajo real (archivos, SQLite) y los cuadros. Cada
  /// vuelta permite completar un paso de E/S: con el reloj simulado, la
  /// continuación de cada `await` real solo corre al bombear un cuadro.
  Future<void> work(WidgetTester tester, {int rounds = 40}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  /// Como [work], pero se detiene en cuanto aparece [finder].
  Future<void> workUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 500 && finder.evaluate().isEmpty; i++) {
      await work(tester, rounds: 1);
    }
  }

  testWidgets('crear una copia, cambiar datos y restaurarla', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPathsProvider.overrideWithValue(paths),
          // Igual que el provider real, pero en el mismo isolate.
          databaseProvider.overrideWith((ref) {
            if (ref.watch(databaseSuspendedProvider)) {
              throw const DatabaseSuspendedException();
            }
            final db = openFile(dbFile);
            ref.onDispose(() => unawaited(closeQuietly(db)));
            return db;
          }),
          ...securityOverrides(),
          backupExchangeProvider.overrideWithValue(exchange),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 11, 30, 15, 20)),
          ),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await work(tester);
    // Deja terminar la presentación de marca de la entrada.
    for (
      var i = 0;
      i < 500 && find.byType(BrandIntro).evaluate().isNotEmpty;
      i++
    ) {
      await work(tester, rounds: 1);
    }
    await tester.tap(find.text('Omitir por ahora'));
    await work(tester);
    await tester.tap(find.text('Ajustes'));
    await work(tester);
    await tester.scrollUntilVisible(find.text('Copias de seguridad'), 200);
    await tester.tap(find.text('Copias de seguridad'));
    await work(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('backup-last'))).data,
      'Aún no has creado ninguna en este teléfono',
    );

    // Crear (sin contraseña) y compartir.
    await tester.tap(find.byKey(const Key('backup-create')));
    await work(tester);
    await tester.tap(find.byKey(const Key('backup-create-confirm')));
    await workUntil(tester, find.text('30 nov 2026, 15:20'));
    final shared = exchange.shared;
    expect(shared, isNotNull);
    expect(p.basename(shared!.path), 'finanzas-respaldo-20261130-152000.zip');
    expect(
      tester.widget<Text>(find.byKey(const Key('backup-last'))).data,
      '30 nov 2026, 15:20',
    );

    // Un movimiento posterior a la copia.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).last),
    );
    await tester.runAsync(
      () => record(container.read(databaseProvider), 'Mercado', 50000),
    );
    expect(
      await tester.runAsync(
        () => descriptions(container.read(databaseProvider)),
      ),
      containsAll(['Café', 'Mercado']),
    );

    // Restaurar: revisar, confirmar escribiendo la palabra.
    exchange.toPick = await tester.runAsync(
      () => shared.copy(p.join(root.path, 'elegida.zip')),
    );
    await tester.tap(find.byKey(const Key('backup-restore')));
    await workUntil(tester, find.byKey(const Key('review-status')));
    await work(tester); // Termina la transición de la página.
    expect(
      tester.widget<Text>(find.byKey(const Key('review-status'))).data,
      'La copia está completa y se puede restaurar.',
    );
    expect(find.text('Copia del 30 nov 2026, 15:20'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('review-restore')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('review-restore')));
    await work(tester);
    final confirm = find.byKey(const Key('restore-confirm'));
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('restore-confirm-word')),
      'restaurar',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
    await tester.tap(confirm);
    await workUntil(tester, find.textContaining('Datos restaurados'));

    expect(find.textContaining('Datos restaurados'), findsOneWidget);
    expect(
      await tester.runAsync(
        () => descriptions(container.read(databaseProvider)),
      ),
      ['Café'],
    );
    // La copia automática de antes de restaurar aparece para deshacer.
    await tester.scrollUntilVisible(find.text('Copias automáticas'), 200);
    expect(find.textContaining('Antes de restaurar'), findsOneWidget);
    // El archivo elegido (copia temporal) se borró.
    expect(exchange.toPick!.existsSync(), isFalse);

    // Cerrar todo antes de borrar la carpeta temporal.
    await tester.pumpWidget(const SizedBox.shrink());
    await work(tester, rounds: 2);
  });
}

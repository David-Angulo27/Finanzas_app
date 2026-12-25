import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection, Value;
import 'package:drift/native.dart';
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/app_lock.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/widget_bridge.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/security/presentation/brand_intro.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/fake_auth.dart';
import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/test_database.dart';

/// Lo que quedó escrito en el widget de la pantalla de inicio.
final class _PhoneWidget implements WidgetBridge {
  String content = '';

  @override
  bool get isSupported => true;

  @override
  Future<void> save(String content) async => this.content = content;

  @override
  Future<String?> avatarKey() async => null;

  @override
  Future<bool> hasWidget() async => false;

  @override
  Future<void> saveAvatar(String key, WidgetAvatar avatar) async {}
}

AppDatabase openFile(File file) => AppDatabase(
  DatabaseConnection(NativeDatabase(file), closeStreamsSynchronously: true),
);

void main() {
  late Directory root;
  late File dbFile;
  late AppPaths paths;
  late MemorySecureStore store;
  late File receipt;
  late File safetyCopy;
  late _PhoneWidget phoneWidget;
  late FakeCaptureBridge capture;

  // Recién instalada: el recorrido inicial (que incluye elegir la cuenta).
  final fresh = find.byKey(const Key('onboarding-skip'));
  final confirm = find.byKey(const Key('erase-confirm'));

  setUp(() async {
    root = Directory.systemTemp.createTempSync('finanzas_erase_flow');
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
    receipt = File(p.join(root.path, 'support', 'comprobantes', 'recibo.jpg'))
      ..createSync(recursive: true)
      ..writeAsStringSync('foto');
    safetyCopy = File(p.join(root.path, 'support', 'respaldos', 'auto.zip'))
      ..createSync(recursive: true)
      ..writeAsStringSync('copia');

    // Un teléfono en uso: recorrido hecho, un gasto, PIN y fecha de copia.
    final db = openFile(dbFile);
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
    await DriftLedgerRepository(db).record(
      ExpenseDraft(
        date: LocalDate(2026, 11, 28),
        amount: Money.major(8000, 'COP'),
        accountId: account,
        categoryId: food,
        description: 'Café',
      ),
    );
    // Con la captura encendida y su presentación ya vista.
    final captureSettings = DriftCaptureSettingsRepository(db);
    await captureSettings.setEnabled(enabled: true);
    await captureSettings.markIntroSeen(DateTime(2026, 11, 28));
    await db.close();
    phoneWidget = _PhoneWidget();
    capture = FakeCaptureBridge(allowed: true);
    store = MemorySecureStore({
      'last_backup_at': DateTime(2026, 11).toUtc().toIso8601String(),
    });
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

  /// Deja avanzar el trabajo real (archivos, SQLite) y los cuadros.
  Future<void> work(WidgetTester tester, {int rounds = 40}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> workUntil(WidgetTester tester, Finder finder) async {
    for (var i = 0; i < 500 && finder.evaluate().isEmpty; i++) {
      await work(tester, rounds: 1);
    }
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    required AccountMode mode,
    required FakeAuthService auth,
  }) async {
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
          ...securityOverrides(store: store, accountMode: mode, auth: auth),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 11, 28, 15)),
          ),
          widgetBridgeProvider.overrideWithValue(phoneWidget),
          captureBridgeProvider.overrideWithValue(capture),
        ],
        child: const FinanzasApp(),
      ),
    );
    await work(tester);
    for (
      var i = 0;
      i < 500 && find.byType(BrandIntro).evaluate().isNotEmpty;
      i++
    ) {
      await work(tester, rounds: 1);
    }
    await workUntil(tester, find.text('Ajustes'));
    await tester.tap(find.text('Ajustes'));
    await work(tester);
  }

  Future<void> openDialog(WidgetTester tester, String key) async {
    final tile = find.byKey(Key(key));
    await tester.scrollUntilVisible(tile, 300);
    // Que quede entero en pantalla, no detrás de la barra de pestañas.
    await tester.ensureVisible(tile);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await work(tester);
  }

  Future<List<String>> descriptions() async {
    final db = openFile(dbFile);
    try {
      return [
        for (final t in await DriftLedgerRepository(
          db,
        ).watchTransactions().first)
          t.description ?? '',
      ];
    } finally {
      await db.close();
    }
  }

  testWidgets('borrar todos los datos: hay que escribir BORRAR; la app queda '
      'como recién instalada', (tester) async {
    final auth = FakeAuthService();
    await pumpApp(tester, mode: AccountMode.local, auth: auth);
    // Sin cuenta de Google no aparece "Eliminar mi cuenta".
    expect(find.byKey(const Key('erase-account')), findsNothing);
    expect(phoneWidget.content, contains('Café'));
    expect(capture.wallet, isNotEmpty);

    // "Hacer copia primero" lleva a las copias sin borrar nada.
    await openDialog(tester, 'erase-data');
    await tester.tap(find.byKey(const Key('erase-backup-first')));
    await work(tester);
    expect(find.byKey(const Key('backup-create')), findsOneWidget);
    expect(receipt.existsSync(), isTrue);
    // Botón "atrás" del sistema.
    await tester.binding.handlePopRoute();
    await work(tester);

    await openDialog(tester, 'erase-data');
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('erase-confirm-field')),
      'borra',
    );
    await tester.pump();
    expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
    await tester.enterText(
      find.byKey(const Key('erase-confirm-field')),
      'borrar',
    );
    await tester.pump();
    await tester.tap(confirm);
    await workUntil(tester, fresh);

    expect(fresh, findsOneWidget);
    expect(store.values, isEmpty);
    expect(receipt.existsSync(), isFalse);
    expect(safetyCopy.existsSync(), isFalse);
    expect(auth.deleted, isEmpty);
    // Fuera de la app tampoco queda nada: ni en el widget ni escuchando.
    await work(tester);
    expect(phoneWidget.content, isNot(contains('Café')));
    expect(capture.wallet, isEmpty);
    expect(capture.sms, isFalse);
    expect(await tester.runAsync(descriptions), isEmpty);
  });

  testWidgets('con PIN, lo pide antes de borrar', (tester) async {
    await pumpApp(tester, mode: AccountMode.local, auth: FakeAuthService());
    final ref = ProviderScope.containerOf(
      tester.element(find.byType(FinanzasApp)),
    );
    await tester.runAsync(() async {
      await SecurityRepository(store, testPinHasher).setPin('2580');
      await ref.read(appLockProvider.notifier).reload();
    });

    Future<void> confirmErase() async {
      await openDialog(tester, 'erase-data');
      await tester.enterText(
        find.byKey(const Key('erase-confirm-field')),
        'BORRAR',
      );
      await tester.pump();
      await tester.tap(confirm);
      await work(tester);
      expect(find.text('Ingresa tu PIN actual'), findsOneWidget);
    }

    // Si se devuelve, no se borra nada.
    await confirmErase();
    await tester.binding.handlePopRoute();
    await work(tester);
    expect(receipt.existsSync(), isTrue);
    expect(store.values, isNotEmpty);

    await confirmErase();
    for (final digit in '2580'.split('')) {
      await tester.tap(find.byKey(Key('pin-key-$digit')));
      await tester.pump();
    }
    await workUntil(tester, fresh);
    expect(fresh, findsOneWidget);
    expect(store.values, isEmpty);
    expect(receipt.existsSync(), isFalse);
  });

  testWidgets('eliminar la cuenta: si falla no se borra nada; si funciona '
      'se elimina en Google y se borran los datos', (tester) async {
    final auth = FakeAuthService(session: testGoogleUser)
      ..failWith = AuthErrorKind.network;
    await pumpApp(tester, mode: AccountMode.google, auth: auth);

    Future<void> confirmDelete() async {
      await openDialog(tester, 'erase-account');
      expect(find.text('¿Eliminar tu cuenta?'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('erase-confirm-field')),
        'BORRAR',
      );
      await tester.pump();
      await tester.tap(confirm);
      await work(tester);
    }

    await confirmDelete();
    expect(find.textContaining('necesita internet'), findsOneWidget);
    expect(auth.deleted, isEmpty);
    expect(receipt.existsSync(), isTrue);
    expect(store.values, isNotEmpty);
    expect(await tester.runAsync(descriptions), ['Café']);

    auth.failWith = null;
    await confirmDelete();
    await workUntil(tester, fresh);
    expect(auth.deleted, [testGoogleUser.uid]);
    expect(auth.session, isNull);
    expect(fresh, findsOneWidget);
    expect(store.values, isEmpty);
    expect(receipt.existsSync(), isFalse);
    expect(await tester.runAsync(descriptions), isEmpty);
  });
}

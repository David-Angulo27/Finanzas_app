import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/drive_backup.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/backup/app_paths.dart';
import 'package:finanzas_app/data/backup/backup_cipher.dart';
import 'package:finanzas_app/data/backup/backup_exchange.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_attachment_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/domain/backup/drive_backup.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/backup/presentation/backup_page.dart';
import 'package:finanzas_app/features/permissions/permission_texts.dart';
import 'package:finanzas_app/features/security/presentation/brand_intro.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/attachment_fakes.dart';
import '../helpers/fake_auth.dart';
import '../helpers/fake_drive.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

/// Google Drive, "Guardar como" y selector simulados.
final class FakeBackupExchange implements BackupExchange {
  File? savedToDrive;
  File? savedElsewhere;
  File? toPick;
  bool driveInstalled = true;
  bool cancelSave = false;

  @override
  Future<void> saveToDrive(File file) async {
    if (!driveInstalled) throw SystemBackupExchange.driveMissing;
    savedToDrive = file;
  }

  @override
  Future<bool> saveElsewhere(File file) async {
    if (cancelSave) return false;
    savedElsewhere = file;
    return true;
  }

  @override
  Future<File?> pick() async => toPick;
}

/// Contraseña de las copias en estas pruebas: no debe aparecer en ningún log.
const backupPassword = 'clave-secreta-9F2x';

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
    await fundCash(db);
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

  testWidgets('crear una copia cifrada, guardarla en Drive, cambiar datos y '
      'restaurarla; la contraseña no aparece en los logs', (tester) async {
    final logs = <String>[];
    final originalDebugPrint = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
    addTearDown(() => debugPrint = originalDebugPrint);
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
          backupCipherProvider.overrideWithValue(
            const BackupCipher(iterations: 1000),
          ),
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
    await skipOnboarding(tester, settle: () => work(tester));
    await tester.tap(find.text('Ajustes'));
    await work(tester);
    await tester.scrollUntilVisible(find.text('Copias de seguridad'), 200);
    // La isla de navegación tapa lo de abajo.
    await Scrollable.ensureVisible(
      tester.element(find.text('Copias de seguridad')),
      alignment: 0.5,
    );
    await work(tester);
    await tester.tap(find.text('Copias de seguridad'));
    await work(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('backup-last'))).data,
      'Aún no has creado ninguna en este teléfono',
    );

    expect(find.text('Tus datos están protegidos'), findsOneWidget);

    // Crear: la contraseña es obligatoria.
    await tester.tap(find.byKey(const Key('backup-create')));
    await work(tester);
    await tester.tap(find.byKey(const Key('backup-create-confirm')));
    await work(tester);
    expect(find.text('Usa al menos 8 caracteres.'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('backup-password')),
      backupPassword,
    );
    await tester.enterText(
      find.byKey(const Key('backup-password-confirm')),
      backupPassword,
    );
    await tester.tap(find.byKey(const Key('backup-create-confirm')));
    await workUntil(tester, find.text('Tu copia está lista'));
    await work(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('backup-ready-file'))).data,
      startsWith('hoymoni-copia-20261130-152000.cifrado'),
    );
    expect(find.byKey(const Key('backup-missing-attachments')), findsNothing);

    // Guardar en Google Drive.
    await tester.tap(find.byKey(const Key('backup-save-drive')));
    await work(tester);
    final saved = exchange.savedToDrive;
    expect(saved, isNotNull);
    expect(find.byKey(const Key('backup-save-status')), findsOneWidget);
    // Cifrada: nada del contenido en claro.
    final savedBytes = (await tester.runAsync(saved!.readAsBytes))!;
    expect(BackupCipher.looksEncrypted(savedBytes), isTrue);
    expect(String.fromCharCodes(savedBytes).contains('SQLite'), isFalse);
    await tester.tap(find.byKey(const Key('backup-ready-done')));
    await work(tester);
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

    // Restaurar: elegir, contraseña (primero una equivocada), revisar.
    exchange.toPick = await tester.runAsync(
      () => saved.copy(p.join(root.path, 'elegida.cifrado')),
    );
    await tester.tap(find.byKey(const Key('backup-restore')));
    await workUntil(tester, find.byKey(const Key('backup-open-password')));
    await tester.enterText(
      find.byKey(const Key('backup-open-password')),
      'no-es-la-clave',
    );
    await tester.tap(find.text('Abrir'));
    await workUntil(tester, find.textContaining('no es correcta'));
    // Nada cambió con la contraseña equivocada.
    expect(
      await tester.runAsync(
        () => descriptions(container.read(databaseProvider)),
      ),
      containsAll(['Café', 'Mercado']),
    );
    await tester.enterText(
      find.byKey(const Key('backup-open-password')),
      backupPassword,
    );
    await tester.tap(find.text('Abrir'));
    await workUntil(tester, find.byKey(const Key('review-status')));
    await work(tester); // Termina la transición de la página.
    expect(
      tester.widget<Text>(find.byKey(const Key('review-status'))).data,
      'La copia está completa y se puede restaurar.',
    );
    expect(
      find.text('Copia del 30 nov 2026, 15:20 · protegida con contraseña'),
      findsOneWidget,
    );
    for (final label in [
      'Préstamos',
      'Deudas con personas',
      'Tarjetas débito',
    ]) {
      expect(find.text(label), findsOneWidget);
    }

    // El resumen es largo: el botón puede quedar abajo, sin dibujar aún.
    await tester.scrollUntilVisible(
      find.byKey(const Key('review-restore')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('review-restore')));
    await work(tester);
    expect(find.text('Vas a restaurar una copia de seguridad'), findsOneWidget);
    await tester.tap(find.byKey(const Key('restore-confirm')));
    await workUntil(tester, find.textContaining('Datos restaurados'));

    expect(find.textContaining('Datos restaurados'), findsOneWidget);
    expect(
      await tester.runAsync(
        () => descriptions(container.read(databaseProvider)),
      ),
      ['Café'],
    );
    // La copia automática de antes de restaurar aparece para deshacer.
    await tester.scrollUntilVisible(
      find.text('Copias antes de restaurar'),
      200,
    );
    expect(find.textContaining('Antes de restaurar'), findsOneWidget);
    // El archivo elegido (copia temporal) se borró.
    expect(exchange.toPick!.existsSync(), isFalse);

    // La contraseña nunca se escribió en un log.
    expect(logs.where((l) => l.contains(backupPassword)), isEmpty);

    // Cerrar todo antes de borrar la carpeta temporal.
    await tester.pumpWidget(const SizedBox.shrink());
    await work(tester, rounds: 2);
  });

  /// Abre la app ya configurada, con la cuenta de Google guardada en el
  /// teléfono pero sin conexión, y entra a Ajustes › Copias de seguridad.
  Future<void> openBackupsOffline(
    WidgetTester tester, {
    List<Override> more = const [],
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final offline = FakeAuthService(session: testGoogleUser)
      ..failWith = AuthErrorKind.network;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPathsProvider.overrideWithValue(paths),
          databaseProvider.overrideWith((ref) {
            if (ref.watch(databaseSuspendedProvider)) {
              throw const DatabaseSuspendedException();
            }
            final db = openFile(dbFile);
            ref.onDispose(() => unawaited(closeQuietly(db)));
            return db;
          }),
          ...securityOverrides(accountMode: AccountMode.google, auth: offline),
          backupExchangeProvider.overrideWithValue(exchange),
          backupCipherProvider.overrideWithValue(
            const BackupCipher(iterations: 1000),
          ),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 11, 30, 15, 20)),
          ),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          ...more,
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
    await skipOnboarding(tester, settle: () => work(tester));
    await tester.tap(find.text('Ajustes'));
    await work(tester);
    await tester.scrollUntilVisible(find.text('Copias de seguridad'), 200);
    // Arriba de la lista: no queda detrás de la barra de navegación.
    await tester.ensureVisible(find.text('Copias de seguridad'));
    await work(tester, rounds: 2);
    await tester.tap(find.text('Copias de seguridad'));
    await work(tester);
  }

  testWidgets('copias automáticas en Drive: se explican, se activan con '
      'contraseña, se restauran y se borran', (tester) async {
    final access = FakeDriveAccess();
    final drive = FakeDriveFiles();
    final schedule = FakeBackupSchedule();
    await openBackupsOffline(
      tester,
      more: [
        driveAccessProvider.overrideWithValue(access),
        driveFilesProvider.overrideWithValue(drive),
        backupScheduleProvider.overrideWithValue(schedule),
      ],
    );
    Future<void> tap(String key) async {
      final finder = find.byKey(Key(key));
      for (var i = 0; i < 10 && finder.evaluate().isEmpty; i++) {
        await tester.drag(
          find.bySubtype<ListView>().last,
          const Offset(0, -200),
        );
        await work(tester, rounds: 2);
      }
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.4);
      await work(tester, rounds: 3);
      await tester.tap(finder);
      await work(tester);
    }

    // Apagadas de fábrica, y sin pedir nada.
    expect((access.tokens, access.asked), (0, 0));
    expect(schedule.current, isNull);

    // "Ahora no": no se pide el permiso.
    await tap('drive-activate');
    expect(find.text(PermissionTexts.driveBackup.title), findsOneWidget);
    await tester.tap(find.text('Ahora no'));
    await work(tester);
    expect(access.asked, 0);

    await tap('drive-activate');
    await tester.tap(find.text('Activar copias'));
    await work(tester);
    expect(find.textContaining('Sin esta contraseña'), findsOneWidget);
    expect(access.asked, 0);
    for (final field in ['drive-password-field', 'drive-password-confirm']) {
      await tester.enterText(find.byKey(Key(field)), backupPassword);
    }
    await tester.tap(find.byKey(const Key('drive-password-save')));
    await workUntil(tester, find.textContaining('ya está en tu Google Drive'));
    expect(access.asked, 1);
    expect(drive.files, hasLength(1));
    expect(BackupCipher.looksEncrypted(drive.files.values.single), isTrue);
    expect(schedule.current, (DriveFrequency.weekly, true));
    expect(
      tester.widget<Text>(find.byKey(const Key('drive-last'))).data,
      isNot('Todavía ninguna'),
    );

    await tap('drive-wifi');
    expect(schedule.current, (DriveFrequency.weekly, false));
    await tester.tap(find.text('Cada día'));
    await work(tester);
    expect(schedule.current, (DriveFrequency.daily, false));

    // Restaurar pide la contraseña y muestra qué trae.
    await tap('drive-copies');
    await tester.tap(find.byIcon(Icons.lock_outline));
    await workUntil(tester, find.byKey(const Key('backup-open-password')));
    await tester.enterText(
      find.byKey(const Key('backup-open-password')),
      backupPassword,
    );
    await tester.tap(find.text('Abrir'));
    await workUntil(tester, find.byType(BackupReviewPage));
    expect(
      find.text('La copia está completa y se puede restaurar.'),
      findsOneWidget,
    );
    await tester.binding.handlePopRoute();
    await work(tester);

    // Desactivar y borrarlas. El mensaje de antes sigue a la vista: el reloj
    // de la prueba casi no avanza.
    ScaffoldMessenger.of(tester.element(find.byType(BackupPage)))
        .clearSnackBars();
    await work(tester);
    await tap('drive-off');
    await tester.tap(find.byKey(const Key('drive-off-delete')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('drive-off-confirm')));
    await workUntil(tester, find.byKey(const Key('drive-activate')));
    expect(drive.files, isEmpty);
    expect(schedule.current, isNull);
    expect(access.revoked, isNotEmpty);

    await tester.pumpWidget(const SizedBox());
    await work(tester);
  });

  testWidgets('en Drive los comprobantes van aparte: primero se restauran los '
      'datos y después se descargan', (tester) async {
    // Un comprobante del café.
    final db = openFile(dbFile);
    await tester.runAsync(() async {
      final tx = (await DriftLedgerRepository(
        db,
      ).watchTransactions().first).first.id;
      await DriftAttachmentRepository(db, paths.attachmentsDirectory).add(
        tx,
        pickedFile(Directory(p.join(root.path, 'elegidos')), size: 4000),
      );
      await db.close();
    });
    final folder = Directory(p.join(root.path, 'support', 'comprobantes'));
    final drive = FakeDriveFiles();
    await openBackupsOffline(
      tester,
      more: [
        driveAccessProvider.overrideWithValue(FakeDriveAccess()),
        driveFilesProvider.overrideWithValue(drive),
        backupScheduleProvider.overrideWithValue(FakeBackupSchedule()),
        attachmentToolsProvider.overrideWithValue(FakeAttachmentTools()),
        cacheDirectoryProvider.overrideWithValue(
          () async => Directory(p.join(root.path, 'cache')),
        ),
      ],
    );
    Future<void> tap(String key) async {
      final finder = find.byKey(Key(key));
      for (var i = 0; i < 10 && finder.evaluate().isEmpty; i++) {
        await tester.drag(
          find.bySubtype<ListView>().last,
          const Offset(0, -200),
        );
        await work(tester, rounds: 2);
      }
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.4);
      await work(tester, rounds: 3);
      await tester.tap(finder);
      await work(tester);
    }

    await tap('drive-activate');
    await tester.tap(find.text('Activar copias'));
    await work(tester);
    for (final field in ['drive-password-field', 'drive-password-confirm']) {
      await tester.enterText(find.byKey(Key(field)), backupPassword);
    }
    await tester.tap(find.byKey(const Key('drive-password-save')));
    await workUntil(tester, find.textContaining('ya está en tu Google Drive'));
    expect(drive.files, hasLength(2));
    expect(
      tester
          .widget<SwitchListTile>(
            find.descendant(
              of: find.byKey(const Key('drive-attachments')),
              matching: find.byType(SwitchListTile),
            ),
          )
          .value,
      isTrue,
    );

    ScaffoldMessenger.of(tester.element(find.byType(BackupPage)))
        .clearSnackBars();
    await work(tester);

    // Otro teléfono: los datos están, pero no el archivo.
    folder.listSync().single.deleteSync();
    await tap('drive-copies');
    // El comprobante suelto no aparece como si fuera una copia.
    await tester.tap(find.byIcon(Icons.lock_outline));
    await workUntil(tester, find.byKey(const Key('backup-open-password')));
    await tester.enterText(
      find.byKey(const Key('backup-open-password')),
      backupPassword,
    );
    await tester.tap(find.text('Abrir'));
    await workUntil(tester, find.byKey(const Key('review-status')));
    await work(tester);
    expect(
      find.textContaining('1 comprobante se descargará de tu Google Drive'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('review-restore')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('review-restore')));
    await work(tester);
    await tester.tap(find.byKey(const Key('restore-confirm')));
    await workUntil(
      tester,
      find.textContaining('Tus comprobantes se están descargando'),
    );
    for (var i = 0; i < 100 && folder.listSync().isEmpty; i++) {
      await work(tester, rounds: 1);
    }
    expect((folder.listSync().single as File).lengthSync(), 4000);

    await tester.pumpWidget(const SizedBox());
    await work(tester);
  });

  testWidgets('sin conexión la copia se crea igual; sin Google Drive se '
      'avisa; cancelar "Guardar" o la restauración no cambia nada', (
    tester,
  ) async {
    exchange
      ..driveInstalled = false
      ..cancelSave = true;
    // Un comprobante cuyo archivo ya no está en el teléfono.
    await tester.runAsync(() async {
      final db = openFile(dbFile);
      await db.customStatement(
        'INSERT INTO attachments '
        '(id, transaction_id, file_name, original_name, mime_type, size_bytes) '
        "SELECT 'a1', id, 'perdido.jpg', 'recibo.jpg', 'image/jpeg', 10 "
        'FROM transactions LIMIT 1',
      );
      await db.close();
    });
    await openBackupsOffline(tester);

    await tester.tap(find.byKey(const Key('backup-create')));
    await work(tester);
    await tester.enterText(
      find.byKey(const Key('backup-password')),
      backupPassword,
    );
    await tester.enterText(
      find.byKey(const Key('backup-password-confirm')),
      backupPassword,
    );
    await tester.tap(find.byKey(const Key('backup-create-confirm')));
    await workUntil(tester, find.text('Tu copia está lista'));
    await work(tester);

    expect(
      tester
          .widget<Text>(find.byKey(const Key('backup-missing-attachments')))
          .data,
      startsWith('1 comprobante no quedó en la copia'),
    );

    // Drive no está instalado: se explica qué hacer.
    await tester.tap(find.byKey(const Key('backup-save-drive')));
    await work(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('backup-save-error'))).data,
      contains('No encontramos Google Drive'),
    );
    // Cancelar "Guardar como" no muestra nada guardado.
    await tester.tap(find.byKey(const Key('backup-save-elsewhere')));
    await work(tester);
    expect(find.byKey(const Key('backup-save-status')), findsNothing);
    expect(exchange.savedElsewhere, isNull);
    // Guardar en otro lugar.
    exchange.cancelSave = false;
    await tester.tap(find.byKey(const Key('backup-save-elsewhere')));
    await work(tester);
    expect(
      tester.widget<Text>(find.byKey(const Key('backup-save-status'))).data,
      'Copia guardada.',
    );
    final saved = exchange.savedElsewhere!;
    await tester.tap(find.byKey(const Key('backup-ready-done')));
    await work(tester);

    // Restaurar y cancelar en la confirmación: nada cambia.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).last),
    );
    await tester.runAsync(
      () => record(container.read(databaseProvider), 'Mercado', 50000),
    );
    exchange.toPick = await tester.runAsync(
      () => saved.copy(p.join(root.path, 'elegida.cifrado')),
    );
    await tester.tap(find.byKey(const Key('backup-restore')));
    await workUntil(tester, find.byKey(const Key('backup-open-password')));
    await tester.enterText(
      find.byKey(const Key('backup-open-password')),
      backupPassword,
    );
    await tester.tap(find.text('Abrir'));
    await workUntil(tester, find.byKey(const Key('review-status')));
    await work(tester);
    // El resumen es largo: el botón puede quedar abajo, sin dibujar aún.
    await tester.scrollUntilVisible(
      find.byKey(const Key('review-restore')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('review-restore')));
    await work(tester);
    await tester.tap(find.byKey(const Key('restore-cancel')));
    await work(tester);
    expect(find.text('Revisar copia'), findsOneWidget);
    await tester.tap(find.text('Cancelar'));
    await work(tester);

    expect(find.textContaining('Datos restaurados'), findsNothing);
    expect(find.text('Copias antes de restaurar'), findsNothing);
    expect(
      await tester.runAsync(
        () => descriptions(container.read(databaseProvider)),
      ),
      containsAll(['Café', 'Mercado']),
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await work(tester, rounds: 2);
  });
}

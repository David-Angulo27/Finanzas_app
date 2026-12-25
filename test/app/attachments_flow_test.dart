import 'dart:io';

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/attachment_picker.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_attachment_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/attachments/attachment.dart';
import 'package:finanzas_app/domain/attachments/attachment_storage.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/attachments/presentation/attachment_thumb.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/achievements.dart';
import '../helpers/attachment_fakes.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

/// Comprobantes de principio a fin (D84): adjuntar al crear y al editar, ver,
/// compartir, eliminar desde el movimiento y desde Ajustes, y recuperar la
/// foto que se tomó mientras Android cerraba la app.
void main() {
  late AppDatabase db;
  late Directory root;
  late Directory dir;
  late Directory picked;
  late FakeAttachmentPicker picker;
  late FakeAttachmentTools tools;
  late FakeSharer sharer;
  late String lunch;

  AttachmentFile photo({String name = 'factura.jpg', int extra = 0}) =>
      pickedFile(picked, name: name, bytes: [...onePixelPng, extra]);
  AttachmentFile pdf() => pickedFile(
    picked,
    name: 'extracto.pdf',
    mimeType: AttachmentRules.pdf,
    size: 500,
  );

  setUp(() async {
    db = createTestDatabase();
    root = Directory.systemTemp.createTempSync('flujo_comprobantes');
    dir = Directory(p.join(root.path, 'comprobantes'))..createSync();
    picked = Directory(p.join(root.path, 'cache', 'comprobantes-nuevos'));
    picker = FakeAttachmentPicker();
    tools = FakeAttachmentTools();
    sharer = FakeSharer();
    final bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    final ledger = DriftLedgerRepository(db);
    ExpenseDraft expense(String description, LocalDate date) => ExpenseDraft(
      date: date,
      amount: cop(50000),
      accountId: bank,
      categoryId: cats.firstWhere((c) => c.name == 'Alimentación').id,
      description: description,
    );
    lunch = await ledger.record(expense('Almuerzo', today));
    await ledger.record(expense('Mercado', today.addDays(-40)));
  });
  tearDown(() async {
    // Una prueba que falla a medias puede dejar una consulta esperando.
    await db.close().timeout(const Duration(seconds: 5), onTimeout: () {});
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows puede tardar en soltar un archivo.
    }
  });

  /// Deja avanzar lo que de verdad toca archivos, hasta que aparezca (o
  /// desaparezca) algo.
  Future<void> until(WidgetTester tester, bool Function() isDone) async {
    for (var i = 0; i < 300 && !isDone(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(isDone(), isTrue);
    for (var i = 0; i < 25; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Future<void> see(WidgetTester tester, Finder finder) =>
      until(tester, () => finder.evaluate().isNotEmpty);
  Future<void> gone(WidgetTester tester, Finder finder) =>
      until(tester, () => finder.evaluate().isEmpty);

  Future<void> pumpApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 11, 26, 10)),
          ),
          attachmentDirectoryProvider.overrideWithValue(() async => dir),
          cacheDirectoryProvider.overrideWithValue(
            () async => Directory(p.join(root.path, 'cache')),
          ),
          attachmentPickerProvider.overrideWithValue(picker),
          attachmentToolsProvider.overrideWithValue(tools),
          fileSharerProvider.overrideWithValue(sharer),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
  }

  ProviderContainer container(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(FinanzasApp)));

  Future<void> go(WidgetTester tester, String route) async {
    container(tester).read(routerProvider).go(route);
    await tester.pumpAndSettle();
  }

  Future<List<StoredAttachment>> all(WidgetTester tester) async =>
      (await tester.runAsync(
        () => DriftAttachmentRepository(db, () async => dir).watchAll().first,
      ))!;

  Future<void> attach(
    WidgetTester tester,
    String transactionId,
    List<AttachmentFile> files,
  ) => tester.runAsync(() async {
    final repo = DriftAttachmentRepository(db, () async => dir);
    for (final f in files) {
      await repo.add(transactionId, f);
    }
  });

  testWidgets('al crear: se elige antes de guardar, se ve sin bajar y queda '
      'con el movimiento', (tester) async {
    await pumpApp(tester);
    await go(tester, Routes.transactions);
    await tester.tap(find.byType(FloatingActionButton).last);
    await tester.pumpAndSettle();

    // Con título y texto en los botones, a la vista sin desplazar.
    expect(find.text('Comprobantes').hitTestable(), findsOneWidget);
    for (final label in ['Tomar foto', 'Galería', 'Archivo']) {
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
    picker.next = PickedAttachments([photo(), pdf()]);
    await tester.tap(find.byKey(const Key('attach-gallery')));
    await see(tester, find.text('Comprobantes (2)'));
    expect(picker.asked, [('galería', null)]);
    // Todavía no hay nada guardado.
    expect(dir.listSync(), isEmpty);

    // El mismo archivo otra vez: no, y lo explica.
    picker.next = PickedAttachments([photo(name: 'copia.jpg')]);
    await tester.tap(find.byKey(const Key('attach-gallery')));
    await see(tester, find.byKey(const Key('attach-problem')));
    expect(
      find.text('"copia.jpg" ya está en este movimiento.'),
      findsOneWidget,
    );

    await tester.enterText(find.byKey(const Key('amount')), '12000');
    await tester.enterText(find.byKey(const Key('description')), 'Cena');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Guardar');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await gone(tester, find.byKey(const Key('amount')));

    final saved = await all(tester);
    expect(saved.map((s) => s.title), ['Cena', 'Cena']);
    expect(dir.listSync(), hasLength(2));
    expect(picked.listSync(), isEmpty);
    // En la lista: un clip con el número, no "2 comprobantes".
    expect(find.bySemanticsLabel(RegExp('2 comprobantes')), findsWidgets);
    expect(find.text('2 comprobantes'), findsNothing);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.withReceipt), 1);
  });

  testWidgets('al crear y cancelar, no queda nada', (tester) async {
    await pumpApp(tester);
    await go(tester, Routes.transactions);
    await tester.tap(find.byType(FloatingActionButton).last);
    await tester.pumpAndSettle();
    picker.next = PickedAttachments([photo()]);
    await tester.tap(find.byKey(const Key('attach-photo')));
    await see(tester, find.text('Comprobantes (1)'));
    Navigator.of(tester.element(find.byKey(const Key('amount')))).pop();
    await gone(tester, find.byKey(const Key('amount')));
    expect(await all(tester), isEmpty);
    expect(dir.listSync(), isEmpty);
    expect(picked.listSync(), isEmpty);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.withReceipt), 0);
  });

  testWidgets('al editar: se guarda al momento; ver, compartir y eliminar', (
    tester,
  ) async {
    await pumpApp(tester);
    await go(tester, Routes.transactions);
    await tester.tap(find.text('Almuerzo'));
    await tester.pumpAndSettle();
    picker.next = PickedAttachments([photo()], '"video.mp4": no sirve.');
    await tester.tap(find.byKey(const Key('attach-file')));
    await see(tester, find.text('Comprobantes (1)'));
    expect(picker.asked, [('archivo', lunch)]);
    // Los que no sirvieron, con su motivo.
    expect(find.text('"video.mp4": no sirve.'), findsOneWidget);
    expect((await all(tester)).single.attachment.transactionId, lunch);

    final tile = find.bySemanticsLabel(RegExp(r'^Foto: factura\.jpg'));
    await tester.tap(tile);
    await see(tester, find.byKey(const Key('attachment-share')));
    await tester.tap(find.byKey(const Key('attachment-share')));
    await tester.pump();
    expect(sharer.attachments.single.$1, 'factura.jpg');
    expect(File(sharer.attachments.single.$2).existsSync(), isTrue);

    await tester.tap(find.byKey(const Key('attachment-delete')));
    await tester.pumpAndSettle();
    expect(find.textContaining('El movimiento sigue igual'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Quitar'));
    await gone(tester, find.byKey(const Key('attachment-share')));
    await until(tester, () => dir.listSync().isEmpty);
    expect(await all(tester), isEmpty);
    expect(find.text('Comprobantes'), findsOneWidget);
  });

  testWidgets('Ajustes: por mes y en dos pestañas; ver, ir al movimiento y '
      'borrar un mes', (tester) async {
    await tester.runAsync(() async {
      final txs = await DriftLedgerRepository(db).watchTransactions().first;
      String id(String name) => txs.firstWhere((t) => t.description == name).id;
      final repo = DriftAttachmentRepository(db, () async => dir);
      await repo.add(id('Almuerzo'), photo());
      await repo.add(id('Almuerzo'), photo(name: 'b.jpg', extra: 1));
      await repo.add(id('Almuerzo'), pdf());
      await repo.add(id('Mercado'), photo());
    });
    await pumpApp(tester);
    await go(tester, Routes.settings);
    await tester.scrollUntilVisible(
      find.byKey(const Key('settings-storage')),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('settings-storage'))),
      alignment: 0.4,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-storage')));
    await see(tester, find.text('Noviembre 2026'));

    expect(find.text('Imágenes (3)'), findsOneWidget);
    expect(find.text('Archivos (1)'), findsOneWidget);
    expect(find.text('en 4 comprobantes'), findsOneWidget);
    expect(find.textContaining('2 comprobantes · '), findsOneWidget);
    expect(find.text('Octubre 2026'), findsOneWidget);

    // Un archivo: su vista previa, de qué movimiento es y cómo ir a él.
    await tester.tap(find.text('Archivos (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('extracto.pdf'));
    await see(tester, find.text('1 de 3'));
    expect(find.text('Almuerzo'), findsOneWidget);
    await tester.tap(find.byTooltip('Página siguiente'));
    await see(tester, find.text('2 de 3'));
    await tester.tap(find.byKey(const Key('attachment-open')));
    await tester.pump();
    expect(tools.opened, [('extracto.pdf', AttachmentRules.pdf)]);
    await tester.tap(find.byKey(const Key('attachment-movement')));
    await see(tester, find.byKey(const Key('amount')));
    expect(find.text('Comprobantes (3)'), findsOneWidget);
    Navigator.of(tester.element(find.byKey(const Key('amount')))).pop();
    await tester.pumpAndSettle();

    // Noviembre completo, de una vez.
    await tester.tap(find.text('Imágenes (3)'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('storage-select')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Checkbox).first);
    await tester.pumpAndSettle();
    expect(find.text('2 elegidos'), findsOneWidget);
    await tester.tap(find.byKey(const Key('storage-delete')));
    await tester.pumpAndSettle();
    expect(find.textContaining('los movimientos siguen igual'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar').last);
    await see(tester, find.text('Imágenes (1)'));
    expect(dir.listSync(), hasLength(2));
    final txs = await tester.runAsync(
      () => DriftLedgerRepository(db).watchTransactions().first,
    );
    expect(txs, hasLength(2));
  });

  testWidgets('Ajustes: los de movimientos eliminados, aparte', (tester) async {
    await attach(tester, lunch, [photo()]);
    await tester.runAsync(() => DriftLedgerRepository(db).delete(lunch));
    await pumpApp(tester);
    await go(tester, Routes.storage);
    await see(tester, find.text('De movimientos eliminados'));
    expect(find.textContaining('a los 30 días'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('^Foto de Almuerzo')), findsOneWidget);
    await tester.tap(find.byType(AttachmentThumb));
    await see(tester, find.textContaining('movimiento eliminado'));
    // No se puede ir a un movimiento que ya no está, pero sí borrarlo.
    expect(find.byKey(const Key('attachment-movement')), findsNothing);
    await tester.tap(find.byKey(const Key('attachment-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Eliminar'));
    await see(tester, find.text('No hay imágenes'));
    expect(dir.listSync(), isEmpty);
  });

  testWidgets('un archivo que no se ve aquí se abre con otra app', (
    tester,
  ) async {
    await attach(tester, lunch, [
      pickedFile(
        picked,
        name: 'factura.zip',
        mimeType: AttachmentRules.zip,
        size: 40,
      ),
    ]);
    await pumpApp(tester);
    await go(tester, Routes.storage);
    await tester.tap(find.text('Archivos (1)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('factura.zip'));
    await see(tester, find.text('Abrir con otra app'));
    await tester.tap(find.text('Abrir con otra app'));
    await tester.pump();
    expect(tools.opened.single.$1, 'factura.zip');
  });

  testWidgets('la foto tomada mientras Android cerraba la app: queda en su '
      'movimiento', (tester) async {
    picker.lost = LostAttachments([photo()], transactionId: lunch);
    await pumpApp(tester);
    await until(tester, () => dir.listSync().isNotEmpty);
    expect((await all(tester)).single.title, 'Almuerzo');
    expect(picker.lost, isNull);
  });

  testWidgets('si una de las recuperadas no se puede agregar, las demás sí', (
    tester,
  ) async {
    // La segunda es igual a la primera: esa no se agrega.
    picker.lost = LostAttachments([
      photo(),
      photo(),
      photo(extra: 1),
    ], transactionId: lunch);
    await pumpApp(tester);
    await see(tester, find.textContaining('Se recuperaron 2 de 3'));
    expect(await all(tester), hasLength(2));
    expect(find.textContaining('ya está en este movimiento'), findsOneWidget);
  });

  testWidgets('y si era de un movimiento nuevo, ofrece registrarlo', (
    tester,
  ) async {
    picker.lost = LostAttachments([photo()]);
    await pumpApp(tester);
    await see(tester, find.text('Se recuperó tu comprobante'));
    await tester.tap(find.widgetWithText(FilledButton, 'Registrar').last);
    await see(tester, find.text('Comprobantes (1)'));
    expect(find.byKey(const Key('amount')), findsOneWidget);
  });
}

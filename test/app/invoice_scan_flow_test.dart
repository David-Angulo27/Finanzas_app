import 'dart:io';

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/attachment_picker.dart';
import 'package:finanzas_app/data/io/capture_bridge.dart';
import 'package:finanzas_app/data/io/qr_reader.dart';
import 'package:finanzas_app/data/io/text_reader.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_invoice_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/attachments/attachment.dart';
import 'package:finanzas_app/domain/capture/merchant_catalog.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/invoices/dian_invoice.dart';
import 'package:finanzas_app/domain/invoices/invoice_repository.dart';
import 'package:finanzas_app/domain/invoices/receipt_reader.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/permissions/permission_texts.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/achievements.dart';
import '../helpers/attachment_fakes.dart';
import '../helpers/emoji_finder.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_permissions.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');

// Datos de ejemplo (no son de una factura real).
final _cufe = 'ab12' * 24;
final _qr =
    'NumFac: FE1234\nFecFac: 2026-11-25\nNitFac: 900123456\n'
    'ValFac: 38571.43\nValIva: 7328.57\nValTolFac: 45900.00\n'
    'CUFE: $_cufe\n'
    'QRCode: https://catalogo-vpfe.dian.gov.co/document/searchqr?documentkey='
    '$_cufe';

/// Lector de QR simulado.
final class FakeQrReader implements QrReader {
  List<String> next = const [];
  final read = <String>[];
  int prepared = 0;
  Object? error;

  @override
  Future<void> prepare() async => prepared++;

  @override
  Future<List<String>> readImage(String path) async {
    read.add(path);
    if (error case final error?) throw error;
    return next;
  }
}

/// Lector de texto simulado: cada fila es una línea, una debajo de otra.
final class FakeTextReader implements TextReader {
  List<String> next = const [];
  final read = <String>[];
  Object? error;

  @override
  Future<List<TextLine>> readImage(String path) async {
    read.add(path);
    if (error case final error?) throw error;
    return [
      for (final (i, t) in next.indexed)
        TextLine(t, left: 0, top: i * 40, right: 300, bottom: i * 40 + 30),
    ];
  }
}

/// Escanear el QR de una factura electrónica (D102), leer recibos y
/// pantallazos sin QR (D103) y pedir la cámara por función, solo si falta.
void main() {
  late AppDatabase db;
  late Directory root;
  late Directory dir;
  late Directory picked;
  late FakeAttachmentPicker picker;
  late FakeQrReader qr;
  late FakeTextReader ocr;
  late FakePhonePermissions phone;
  late String bank;
  late String food;

  AttachmentFile photo() =>
      pickedFile(picked, name: 'factura.jpg', bytes: [...onePixelPng, 1]);

  setUp(() async {
    db = createTestDatabase();
    root = Directory.systemTemp.createTempSync('flujo_facturas');
    dir = Directory(p.join(root.path, 'comprobantes'))..createSync();
    picked = Directory(p.join(root.path, 'cache', 'comprobantes-nuevos'));
    picker = FakeAttachmentPicker();
    qr = FakeQrReader();
    ocr = FakeTextReader();
    phone = FakePhonePermissions();
    bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    food = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Alimentación').id;
  });
  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 5), onTimeout: () {});
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows puede tardar en soltar un archivo.
    }
  });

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

  Future<void> openEditor(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(phone: phone),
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
          attachmentToolsProvider.overrideWithValue(FakeAttachmentTools()),
          qrReaderProvider.overrideWithValue(qr),
          textReaderProvider.overrideWithValue(ocr),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    ProviderScope.containerOf(tester.element(find.byType(FinanzasApp)))
        .read(routerProvider)
        .go(Routes.transactions);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FloatingActionButton).last);
    await tester.pumpAndSettle();
  }

  /// Sin cámara: la explica, el teléfono dice que no y abre el escáner para
  /// elegir un archivo.
  Future<void> openScannerWithoutCamera(WidgetTester tester) async {
    phone
      ..camera = false
      ..cameraAnswer = PhoneAnswer.denied;
    await tester.tap(find.byKey(const Key('scan-invoice')));
    await tester.pumpAndSettle();
    expect(find.text(PermissionTexts.cameraForScan.title), findsOneWidget);
    await tester.tap(find.byKey(const Key('permission-continue')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('scan-no-camera')), findsOneWidget);
    expect(qr.prepared, greaterThan(0));
  }

  Future<void> save(WidgetTester tester) async {
    final button = find.widgetWithText(FilledButton, 'Guardar');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await gone(tester, find.byKey(const Key('amount')));
  }

  testWidgets('desde un archivo: llena el gasto, guarda la factura y recuerda '
      'el comercio', (tester) async {
    await openEditor(tester);
    await openScannerWithoutCamera(tester);
    expect(phone.cameraAsked, 1);

    picker.next = PickedAttachments([photo()]);
    qr.next = ['https://www.ejemplo.com/menu', _qr];
    await tester.tap(find.byKey(const Key('scan-pick-file')));
    await see(tester, find.byKey(const Key('invoice-banner')));

    expect(find.text('N.° FE1234 · NIT 900123456'), findsOneWidget);
    expect(find.byKey(const Key('invoice-no-amount')), findsNothing);
    expect(find.text('Factura FE1234'), findsOneWidget);
    // La imagen de la factura queda como comprobante.
    expect(find.text('Comprobantes (1)'), findsOneWidget);
    expect(picker.asked, [('archivo', null)]);

    await tester.enterText(
      find.byKey(const Key('description')),
      'Supermercado Barrio',
    );
    await tester.pump();
    final food = findEmojiText('🍽️ Alimentación');
    await tester.ensureVisible(food);
    await tester.pumpAndSettle();
    await tester.tap(food);
    await tester.pump();
    // Paga desde Bancolombia (Efectivo está en $0).
    final account = find.text('Efectivo').last;
    await tester.ensureVisible(account);
    await tester.pumpAndSettle();
    await tester.tap(account);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bancolombia').last);
    await tester.pumpAndSettle();
    await save(tester);

    final moves = (await tester.runAsync(
      () => DriftLedgerRepository(db).watchTransactions().first,
    ))!;
    final move = moves.single;
    expect(move.amount, cop(45900));
    expect(move.date, LocalDate(2026, 11, 25));
    expect(move.description, 'Supermercado Barrio');
    final match = await tester.runAsync(
      () => DriftInvoiceRepository(db).findByCufe(_cufe),
    );
    expect(match?.transactionId, move.id);
    final rules = (await tester.runAsync(
      () => DriftCaptureSettingsRepository(db).watchMerchantRules().first,
    ))!;
    final rule = rules.single;
    expect(rule.merchantKey, InvoiceRules.ruleKey('900123456'));
    expect(rule.name, 'Supermercado Barrio');
    expect(rule.categoryId, move.categoryId);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.scanned), 1);
    expect(await earnedCount(tester, db, Achievement.withReceipt), 1);
  });

  testWidgets('una factura ya registrada avisa, y el comercio recordado llena '
      'el nombre y la categoría', (tester) async {
    late String other;
    await tester.runAsync(() async {
      other = (await DriftCategoryRepository(
        db,
      ).watchAll().first).firstWhere((c) => c.name == 'Compras').id;
      await DriftInvoiceRepository(db).recordWith(
        DianInvoice(cufe: _cufe, nit: '900123456', total: cop(45900)),
        () => DriftLedgerRepository(db).record(
          ExpenseDraft(
            date: LocalDate(2026, 11, 25),
            amount: cop(45900),
            accountId: bank,
            categoryId: food,
          ),
        ),
      );
      await DriftCaptureSettingsRepository(db).saveMerchantRule(
        MerchantRule(
          merchantKey: InvoiceRules.ruleKey('900123456'),
          name: 'Supermercado Barrio',
          categoryId: other,
          accountId: bank,
        ),
      );
    });
    await openEditor(tester);
    await openScannerWithoutCamera(tester);

    picker.next = PickedAttachments([photo()]);
    qr.next = [_qr];
    await tester.tap(find.byKey(const Key('scan-pick-file')));
    await see(tester, find.text('Esta factura ya está registrada'));
    await tester.tap(find.text('Cancelar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice-banner')), findsNothing);
    expect(find.text('Comprobantes'), findsOneWidget);
    expect(picked.listSync(), isEmpty);

    // Otra vez, y esta vez sí.
    await tester.tap(find.byKey(const Key('scan-invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('permission-continue')));
    await tester.pumpAndSettle();
    picker.next = PickedAttachments([photo()]);
    await tester.tap(find.byKey(const Key('scan-pick-file')));
    await see(tester, find.text('Esta factura ya está registrada'));
    await tester.tap(find.text('Registrar otra vez'));
    await see(tester, find.byKey(const Key('invoice-banner')));
    expect(find.text('Supermercado Barrio'), findsOneWidget);
    await save(tester);

    final moves = (await tester.runAsync(
      () => DriftLedgerRepository(db).watchTransactions().first,
    ))!;
    expect(moves, hasLength(2));
    final latest = moves.firstWhere((m) => m.description != null);
    expect(latest.description, 'Supermercado Barrio');
    expect(latest.categoryId, other);
    expect(
      await tester.runAsync(() => db.select(db.invoiceTable).get()),
      hasLength(2),
    );
  });

  const nothing = 'No encontramos los datos de una factura o un recibo ahí.';

  testWidgets('un archivo sin factura ni recibo lo explica y no lo guarda', (
    tester,
  ) async {
    await openEditor(tester);
    await openScannerWithoutCamera(tester);
    picker.next = PickedAttachments([photo()]);
    qr.next = const [];
    await tester.tap(find.byKey(const Key('scan-pick-file')));
    await see(tester, find.byKey(const Key('scan-hint')));
    expect(find.text(nothing), findsOneWidget);
    expect(picked.listSync(), isEmpty);
    // Sin QR, se leyó el texto.
    expect(ocr.read, hasLength(1));

    // Desde la galería (selector de fotos, sin permisos): un QR que no es de
    // una factura tampoco sirve.
    picker.next = PickedAttachments([photo()]);
    qr.next = const ['WIFI:S:Casa;T:WPA;P:clave;;'];
    await tester.tap(find.byKey(const Key('scan-pick-photo')));
    await tester.pumpAndSettle();
    expect(find.text(nothing), findsOneWidget);
    expect(picker.asked, [('archivo', null), ('galería', null)]);
  });

  group('recibos y pantallazos sin QR (D103)', () {
    final ticket = [
      'SUPERMERCADO EL BARRIO',
      'NIT 900.123.456-7',
      'FECHA 24/11/2026',
      r'SUBTOTAL  $38.571',
      r'IVA  $7.329',
      r'TOTAL  $45.900',
      r'EFECTIVO  $50.000',
      r'CAMBIO  $4.100',
    ];

    testWidgets('una foto del tiquete llena el gasto y recuerda el NIT', (
      tester,
    ) async {
      await openEditor(tester);
      await openScannerWithoutCamera(tester);
      picker.next = PickedAttachments([photo()]);
      ocr.next = ticket;
      // "Foto del recibo" vuelve a pedir la cámara, que sigue sin permiso:
      // aquí la persona la acepta.
      phone.cameraAnswer = PhoneAnswer.granted;
      await tester.tap(find.byKey(const Key('scan-take-photo')));
      await tester.pumpAndSettle();
      expect(find.text(PermissionTexts.cameraForPhoto.title), findsOneWidget);
      await tester.tap(find.byKey(const Key('permission-continue')));
      await see(tester, find.byKey(const Key('receipt-banner')));
      expect(picker.asked, [('foto', null)]);
      expect(find.text('Leído del recibo'), findsOneWidget);
      expect(find.byKey(const Key('receipt-no-amount')), findsNothing);
      expect(find.text('Supermercado El Barrio'), findsOneWidget);
      expect(find.text('Comprobantes (1)'), findsOneWidget);

      final food = findEmojiText('🍽️ Alimentación');
      await tester.ensureVisible(food);
      await tester.pumpAndSettle();
      await tester.tap(food);
      await tester.pump();
      final account = find.text('Efectivo').last;
      await tester.ensureVisible(account);
      await tester.pumpAndSettle();
      await tester.tap(account);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Bancolombia').last);
      await tester.pumpAndSettle();
      await save(tester);

      final move = (await tester.runAsync(
        () => DriftLedgerRepository(db).watchTransactions().first,
      ))!.single;
      expect(move.amount, cop(45900));
      expect(move.date, LocalDate(2026, 11, 24));
      expect(move.description, 'Supermercado El Barrio');
      // Sin CUFE no hay factura que guardar, pero el NIT se recuerda.
      expect(
        await tester.runAsync(() => db.select(db.invoiceTable).get()),
        isEmpty,
      );
      final rule = (await tester.runAsync(
        () => DriftCaptureSettingsRepository(db).watchMerchantRules().first,
      ))!.single;
      expect(rule.merchantKey, InvoiceRules.ruleKey('900123456'));
      expect(rule.name, 'Supermercado El Barrio');
      expect(rule.categoryId, move.categoryId);
      // Logro de Descubre Hoymoni (D111).
      expect(await earnedCount(tester, db, Achievement.scanned), 1);
    });

    testWidgets('un pantallazo de "Recibiste" abre un ingreso', (tester) async {
      await openEditor(tester);
      await openScannerWithoutCamera(tester);
      picker.next = PickedAttachments([photo()]);
      ocr.next = const ['DaviPlata', r'Recibiste $120.000', 'de Ana Gómez'];
      await tester.tap(find.byKey(const Key('scan-pick-photo')));
      await see(tester, find.byKey(const Key('receipt-banner')));
      expect(find.text('Leído del comprobante'), findsOneWidget);
      final type = tester.widget<SegmentedButton<TransactionType>>(
        find.byType(SegmentedButton<TransactionType>),
      );
      expect(type.selected, {TransactionType.income});
      expect(find.text('120.000'), findsOneWidget);
    });

    testWidgets('sin total: lo dice, y el aviso se puede quitar', (
      tester,
    ) async {
      await openEditor(tester);
      await openScannerWithoutCamera(tester);
      picker.next = PickedAttachments([photo()]);
      ocr.next = const ['TIENDA DON PEPE', 'NIT 1020304050', r'ARROZ $3.200'];
      await tester.tap(find.byKey(const Key('scan-pick-file')));
      await see(tester, find.byKey(const Key('receipt-banner')));
      expect(find.byKey(const Key('receipt-no-amount')), findsOneWidget);
      expect(find.text('Tienda Don Pepe'), findsOneWidget);
      await tester.tap(find.byKey(const Key('receipt-remove')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('receipt-banner')), findsNothing);
      expect(find.byKey(const Key('scan-invoice')), findsOneWidget);
    });

    testWidgets('un retiro en cajero de Nequi se guarda como transferencia a '
        'efectivo', (tester) async {
      late String nequi;
      await tester.runAsync(() async {
        nequi = await DriftAccountRepository(db).create(
          AccountInput(
            name: 'Nequi',
            kind: AccountKind.savings,
            currencyCode: 'COP',
            openingBalance: cop(200000),
            openingDate: LocalDate(2026, 1, 1),
          ),
        );
      });
      await openEditor(tester);
      await openScannerWithoutCamera(tester);
      picker.next = PickedAttachments([photo()]);
      ocr.next = const [
        'Nequi',
        'Retiro exitoso',
        '¿Cuánto?',
        r'$ 50.000,00',
        'Retiro en cajero',
      ];
      await tester.tap(find.byKey(const Key('scan-pick-photo')));
      await see(tester, find.byKey(const Key('receipt-banner')));
      expect(find.text('Retiro leído del comprobante'), findsOneWidget);
      final type = tester.widget<SegmentedButton<TransactionType>>(
        find.byType(SegmentedButton<TransactionType>),
      );
      expect(type.selected, {TransactionType.transfer});
      await save(tester);

      final move = (await tester.runAsync(
        () => DriftLedgerRepository(db).watchTransactions().first,
      ))!.single;
      expect(move.type, TransactionType.transfer);
      expect(move.amount, cop(50000));
      expect(move.source?.accountId, nequi);
      final balances = (await tester.runAsync(
        () => DriftAccountRepository(db).watchBalances().first,
      ))!;
      final cash = balances.firstWhere(
        (b) => b.account.kind == AccountKind.cash,
      );
      expect(move.destination?.accountId, cash.account.id);
      expect(move.description, 'Retiro en cajero');
    });

    testWidgets('si el lector de QR no puede con un pantallazo, se lee su '
        'texto igual', (tester) async {
      await openEditor(tester);
      await openScannerWithoutCamera(tester);
      picker.next = PickedAttachments([photo()]);
      qr.error = const DomainException('No se pudo leer esa imagen.');
      ocr.next = const ['Envío exitoso', 'Para', 'PEDRO PEREZ', r'$ 20.000,00'];
      await tester.tap(find.byKey(const Key('scan-pick-photo')));
      await see(tester, find.byKey(const Key('receipt-banner')));
      expect(find.text('Pedro Perez'), findsOneWidget);
      expect(find.text('20.000'), findsOneWidget);
    });

    testWidgets('si Google Play aún prepara el lector, lo dice y no deja '
        'el archivo', (tester) async {
      await openEditor(tester);
      await openScannerWithoutCamera(tester);
      picker.next = PickedAttachments([photo()]);
      ocr.error = const DomainException(
        'Google Play está preparando el lector.',
      );
      await tester.tap(find.byKey(const Key('scan-pick-photo')));
      await see(tester, find.text('Google Play está preparando el lector.'));
      expect(picked.listSync(), isEmpty);
      expect(find.byKey(const Key('scan-pick-photo')), findsOneWidget);
    });

    testWidgets('de un PDF sin QR se lee el texto de la primera página', (
      tester,
    ) async {
      await openEditor(tester);
      await openScannerWithoutCamera(tester);
      picker.next = PickedAttachments([
        pickedFile(
          picked,
          name: 'recibo.pdf',
          mimeType: AttachmentRules.pdf,
          size: 500,
        ),
      ]);
      ocr.next = ticket;
      await tester.tap(find.byKey(const Key('scan-pick-file')));
      await see(tester, find.byKey(const Key('receipt-banner')));
      // Buscó el QR en las tres páginas y el texto solo en la primera; todas
      // se borraron.
      expect(qr.read, hasLength(3));
      expect(ocr.read, [qr.read.first]);
      for (final page in qr.read) {
        expect(File(page).existsSync(), isFalse);
      }
    });
  });

  testWidgets('el QR solo con el enlace: pide escribir el valor', (
    tester,
  ) async {
    await openEditor(tester);
    await openScannerWithoutCamera(tester);
    picker.next = PickedAttachments([
      pickedFile(
        picked,
        name: 'factura.pdf',
        mimeType: AttachmentRules.pdf,
        size: 500,
      ),
    ]);
    qr.next = [
      'https://catalogo-vpfe.dian.gov.co/document/searchqr?documentkey=$_cufe',
    ];
    await tester.tap(find.byKey(const Key('scan-pick-file')));
    await see(tester, find.byKey(const Key('invoice-banner')));
    expect(find.byKey(const Key('invoice-no-amount')), findsOneWidget);
    // Del PDF se leyó la primera página, y se borró después.
    expect(qr.read, hasLength(1));
    expect(File(qr.read.single).existsSync(), isFalse);

    // Se puede quitar la factura y registrar el gasto sin ella.
    await tester.tap(find.byKey(const Key('invoice-remove')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('invoice-banner')), findsNothing);
    expect(find.byKey(const Key('scan-invoice')), findsOneWidget);
  });

  group('Comprobantes › Tomar foto pide la cámara si falta', () {
    testWidgets('la explica, el teléfono pregunta, y la segunda vez ya no', (
      tester,
    ) async {
      phone.camera = false;
      await openEditor(tester);
      picker.next = PickedAttachments([photo()]);
      await tester.tap(find.byKey(const Key('attach-photo')));
      await tester.pumpAndSettle();
      expect(find.text(PermissionTexts.cameraForPhoto.title), findsOneWidget);
      await tester.tap(find.byKey(const Key('permission-continue')));
      await see(tester, find.text('Comprobantes (1)'));
      expect(phone.cameraAsked, 1);
      expect(picker.asked, [('foto', null)]);

      picker.next = const PickedAttachments([]);
      await tester.tap(find.byKey(const Key('attach-photo')));
      await tester.pumpAndSettle();
      expect(find.text(PermissionTexts.cameraForPhoto.title), findsNothing);
      expect(phone.cameraAsked, 1);
      expect(picker.asked, hasLength(2));
    });

    testWidgets('si ya estaba concedida (por el escáner), no pregunta', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.tap(find.byKey(const Key('attach-photo')));
      await tester.pumpAndSettle();
      expect(find.text(PermissionTexts.cameraForPhoto.title), findsNothing);
      expect(phone.cameraAsked, 0);
      expect(picker.asked, [('foto', null)]);
    });

    testWidgets('"Ahora no" o un no del teléfono: no abre la cámara', (
      tester,
    ) async {
      phone
        ..camera = false
        ..cameraAnswer = PhoneAnswer.denied;
      await openEditor(tester);
      await tester.tap(find.byKey(const Key('attach-photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('permission-later')));
      await tester.pumpAndSettle();
      expect(phone.cameraAsked, 0);

      await tester.tap(find.byKey(const Key('attach-photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('permission-continue')));
      await tester.pumpAndSettle();
      expect(find.text(PermissionTexts.cameraDenied), findsOneWidget);
      expect(picker.asked, isEmpty);
    });

    testWidgets('si el teléfono ya no pregunta, ofrece abrir los ajustes', (
      tester,
    ) async {
      phone
        ..camera = false
        ..cameraAnswer = PhoneAnswer.blocked;
      await openEditor(tester);
      await tester.tap(find.byKey(const Key('attach-photo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('permission-continue')));
      await tester.pumpAndSettle();
      expect(find.text(PermissionTexts.cameraBlocked.title), findsOneWidget);
      await tester.tap(find.byKey(const Key('permission-continue')));
      await tester.pumpAndSettle();
      expect(phone.settingsOpened, 1);
      expect(picker.asked, isEmpty);
    });
  });
}

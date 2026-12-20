import 'dart:async';
// Genera imágenes de la bandeja "Movimientos detectados" con datos
// inventados, para revisar el aspecto (D66). No es parte de la suite de pruebas:
//   flutter test tool/capture_preview_test.dart --dart-define=OUT=<carpeta>
// Opcional: --dart-define=W=360 --dart-define=H=640 (tamaño en dp) y
// --dart-define=DARK=true.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_detected_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_pipeline.dart';
import 'package:finanzas_app/domain/capture/parser_template.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/features/capture/presentation/auto_capture_page.dart';
import 'package:finanzas_app/features/capture/presentation/capture_digits_page.dart';
import 'package:finanzas_app/features/capture/presentation/capture_words_page.dart';
import 'package:finanzas_app/features/capture/presentation/detected_page.dart';
import 'package:finanzas_app/features/capture/presentation/teach_format_page.dart';
import 'package:finanzas_app/features/notifications/presentation/notifications_page.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_capture.dart';
import '../test/helpers/fake_notifications.dart';
import '../test/helpers/fake_security.dart';
import '../test/helpers/settle.dart';
import '../test/helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int m, int day) => LocalDate(2026, m, day);

// Fuentes reales (Roboto e íconos) que trae el SDK de Flutter.
String get _fonts => [
  Platform.environment['FLUTTER_ROOT']!,
  'bin',
  'cache',
  'artifacts',
  'material_fonts',
].join(Platform.pathSeparator);

Future<void> _loadFonts() async {
  Future<ByteData> read(String name) async => ByteData.sublistView(
    await File('$_fonts${Platform.pathSeparator}$name').readAsBytes(),
  );
  final roboto = FontLoader('Roboto');
  for (final f in [
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
    'roboto-black.ttf',
  ]) {
    roboto.addFont(read(f));
  }
  await roboto.load();
  // La tipografía de la app (D80).
  final jakarta = FontLoader('PlusJakartaSans');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    jakarta.addFont(
      File('assets/fonts/PlusJakartaSans-$w.ttf')
          .readAsBytes()
          .then(ByteData.sublistView),
    );
  }
  await jakarta.load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(read('materialicons-regular.otf'))).load();
}

void main() {
  late AppDatabase db;

  Future<void> seed(ThemePreference theme) async {
    final ledger = DriftLedgerRepository(db);
    final bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: d(8, 1),
        lastDigits: '5678',
      ),
    );
    final fun = (await DriftCategoryRepository(
      db,
    ).watchAll().first).firstWhere((c) => c.name == 'Entretenimiento');
    await DriftRecurringRepository(db, ledger).create(
      RecurringInput(
        type: TransactionType.expense,
        amount: cop(26900),
        accountId: bank,
        categoryId: fun.id,
        description: 'Netflix',
        frequency: RecurrenceFrequency.monthly,
        startDate: d(11, 28),
      ),
    );
    final detected = DriftDetectedRepository(db, ledger);
    final pipeline = CapturePipeline(
      templates: TemplateSet.parse(
        File('assets/capture/plantillas.json').readAsStringSync(),
        origin: TemplateOrigin.base,
      ),
    );
    for (final (source, text) in const [
      (
        CaptureSource.sms,
        r'Banco: Compraste $45.900 en RAPPI con tu T.Deb *5678 el 26/11/2026 '
            '09:15.',
      ),
      (
        CaptureSource.manual,
        r'Banco: Compraste $30.000 en NETFLIX con tu T.Deb *5678',
      ),
      (
        CaptureSource.sms,
        r'Banco: Compraste $80.000 en FERRETERIA EL SOL con tu T.Deb *0000',
      ),
    ]) {
      final read = pipeline.read(
        RawCapture(
          source: source,
          text: text,
          receivedAt: DateTime(2026, 11, 26, 9, 15),
          sender: source == CaptureSource.sms ? '85540' : null,
        ),
      );
      await detected.add((read as CaptureExtracted).transaction);
    }
    final profile = DriftProfileRepository(db);
    await profile.completeOnboarding(displayName: 'Ana');
    await profile.updateThemePreference(theme);
  }

  testWidgets('pantallas de la app', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    const width = int.fromEnvironment('W', defaultValue: 393);
    const height = int.fromEnvironment('H', defaultValue: 873);
    const dark = bool.fromEnvironment('DARK');
    // Sombras de verdad (en las pruebas se pintan como un borde negro).
    debugDisableShadows = false;
    db = createTestDatabase();
    addTearDown(() => db.close());
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(width * 2.0, height * 2.0);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 64, bottom: 32);
    tester.view.viewPadding = const FakeViewPadding(top: 64, bottom: 32);
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => seed(dark ? ThemePreference.dark : ThemePreference.light),
    );

    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            ...securityOverrides(),
            notificationSchedulerProvider.overrideWithValue(
              FakeNotificationScheduler(),
            ),
            captureBridgeProvider.overrideWithValue(FakeCaptureBridge()),
            clockProvider.overrideWithValue(
              FixedClock(DateTime(2026, 11, 26, 10)),
            ),
          ],
          child: const FinanzasApp(),
        ),
      ),
    );

    Future<void> shot(String name) => tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png')
          .writeAsBytes(png!.buffer.asUint8List(), flush: true);
    });
    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    // La entrada: deja pasar la presentación de marca y para a mitad del
    // conteo.
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 40));
    }
    await shot('00-entrada');
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/brand/logo.png'),
        tester.element(find.byType(Scaffold).first),
      ),
    );
    await tester.pumpAndSettle();
    await shot('00-campana');
    final inbox = find.byKey(const Key('capture-inbox'));
    while (inbox.hitTestable().evaluate().isEmpty) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
      await tester.pumpAndSettle();
    }
    await shot('01-inicio');
    await tap(inbox);
    await shot('02-bandeja');
    await tap(find.byKey(const Key('capture-how')));
    await shot('02-como-llegan');
    await tap(find.byKey(const Key('capture-how')));
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -500));
    await tester.pumpAndSettle();
    await shot('03-bandeja-abajo');
    await tap(find.text('Pegar mensaje'));
    await shot('04-pegar');
    await tester.tapAt(const Offset(10, 20));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, 900));
    await tester.pumpAndSettle();
    final same = find.text('Sí, es el mismo');
    await Scrollable.ensureVisible(tester.element(same), alignment: 0.5);
    await tester.pumpAndSettle();
    await tap(same);
    await shot('05-recurrente');
    await tester.tapAt(const Offset(10, 20));
    await tester.pumpAndSettle();
    final navigator = Navigator.of(tester.element(find.byType(DetectedPage)));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(builder: (_) => const AutoCapturePage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -2000));
    await tester.pumpAndSettle();
    await shot('06-ajustes');
    for (final (name, page) in const [
      ('07-notificaciones', NotificationsPage()),
      ('08-digitos', CaptureDigitsPage()),
      ('09-palabras', CaptureWordsPage()),
    ]) {
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => page)));
      await settleBackgroundTasks(tester);
      await shot(name);
    }
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => const TeachFormatPage(
            text:
                r'Banco Azul informa: movimiento por $45.900 hecho con RAPPI '
                'SAS. Producto *5678 el 26/11/2026. Cuenta ••••••••',
          ),
        ),
      ),
    );
    await settleBackgroundTasks(tester);
    await tap(find.text(r'$45.900'));
    await tap(find.byKey(const Key('teach-merchant')));
    await tap(find.text('RAPPI'));
    await tap(find.text('SAS.'));
    await shot('10-ensenar');
    debugDisableShadows = true;
  });
}

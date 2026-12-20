// Genera imágenes de las pantallas principales con datos inventados, para
// revisar el aspecto (D62). No es parte de la suite de pruebas:
//   flutter test tool/interface_preview_test.dart --dart-define=OUT=<carpeta>
// Opcional: --dart-define=W=360 --dart-define=H=640 (tamaño en dp) y
// --dart-define=DARK=true. Con --dart-define=DEMO=true, los datos ficticios
// de la tienda (solo Inicio y Movimientos).
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_budget_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/dev/demo_data.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:finanzas_app/shared/emojis/hoymoni_emoji.dart';
import 'package:finanzas_app/shared/widgets/page_list_view.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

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
      ),
    );
    final visa = await DriftCardRepository(db, ledger).create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(5000000),
        currentDebt: cop(0),
        openingDate: d(8, 1),
        statementDay: 30,
        dueDay: 15,
      ),
    );
    final cats = {
      for (final c in await DriftCategoryRepository(db).watchAll().first)
        c.name: c.id,
    };
    await ledger.record(
      IncomeDraft(
        date: d(11, 1),
        amount: cop(3000000),
        accountId: bank,
        categoryId: cats['Trabajo']!,
        description: 'Salario de noviembre',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: d(11, 3),
        amount: cop(200000),
        accountId: bank,
        categoryId: cats['Alimentación']!,
        description: 'Mercado del mes en el supermercado',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: d(11, 5),
        amount: cop(600000),
        accountId: visa,
        categoryId: cats['Compras']!,
        installments: 3,
      ),
    );
    await DriftBudgetRepository(db).create(
      BudgetInput(categoryId: cats['Alimentación']!, limit: cop(500000)),
    );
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
    const demo = bool.fromEnvironment('DEMO');
    await tester.runAsync(
      () => demo
          ? seedDemoData(db, today: d(11, 26))
          : seed(dark ? ThemePreference.dark : ThemePreference.light),
    );
    await tester.runAsync(() async {
      if (demo) return;
      final ledger = DriftLedgerRepository(db);
      final accounts = DriftAccountRepository(db);
      final wallet = await accounts.create(
        AccountInput(
          name: 'Nequi',
          kind: AccountKind.wallet,
          currencyCode: 'COP',
          openingBalance: cop(620000),
          openingDate: d(8, 1),
        ),
      );
      final cats = {
        for (final c in await DriftCategoryRepository(db).watchAll().first)
          c.name: c.id,
      };
      var day = 8;
      for (final (name, amount) in const [
        ('Alimentación', 84500),
        ('Compras', 129900),
        ('Alimentación', 45000),
        ('Entretenimiento', 38000),
        ('Salud', 62000),
      ]) {
        await ledger.record(
          ExpenseDraft(
            date: d(11, day += 3),
            amount: cop(amount),
            accountId: wallet,
            categoryId: cats[name] ?? cats['Compras']!,
            description: 'Compra de prueba',
          ),
        );
      }
      for (final m in [9, 10]) {
        await ledger.record(
          ExpenseDraft(
            date: d(m, 12),
            amount: cop(150000 + m * 9000),
            accountId: wallet,
            categoryId: cats['Alimentación']!,
          ),
        );
        await ledger.record(
          IncomeDraft(
            date: d(m, 2),
            amount: cop(400000),
            accountId: wallet,
            categoryId: cats['Trabajo']!,
          ),
        );
      }
    });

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

    Future<void> tab(String name) => tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text(name),
      ),
    );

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
    await tester.runAsync(() async {
      final context = tester.element(find.byType(Scaffold).first);
      await precacheImage(const AssetImage('assets/brand/logo.png'), context);
      for (final e in HoymoniEmoji.values) {
        for (final dark in [false, true]) {
          if (!context.mounted) return;
          await precacheImage(AssetImage(e.asset(dark: dark)), context);
        }
      }
    });
    await tester.pumpAndSettle();
    await shot('01-inicio');

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -180));
    await tester.pumpAndSettle();
    final donut = find.byKey(const Key('home-donut'));
    while (donut.hitTestable().evaluate().isEmpty) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -120));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.byKey(const Key('home-donut')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 130));
    await shot('02-ruleta-zoom');
    await tester.pumpAndSettle();
    await shot('03-ruleta');
    final wheel = tester.getCenter(find.byKey(const Key('wheel')));
    await tester.flingFrom(
      wheel + const Offset(0, 130),
      const Offset(90, 0),
      1200,
    );
    await tester.pumpAndSettle();
    await shot('04-ruleta-girada');
    await tap(find.byKey(const Key('wheel-close')));
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -650));
    await tester.pumpAndSettle();
    await shot('05-inicio-abajo');

    await tester.drag(find.byType(Scrollable).first, const Offset(0, -380));
    await tester.pumpAndSettle();
    await shot('05b-inicio-cuentas');
    await tab('Movimientos');
    await shot('06-movimientos');
    await tester.drag(
      find.bySubtype<PageListView>().hitTestable().first,
      const Offset(0, -150),
    );
    await tester.pumpAndSettle();
    await shot('06-movimientos-vidrio');
    if (demo) {
      debugDisableShadows = true;
      return;
    }
    await tap(find.widgetWithText(FilterChip, 'Categoría'));
    await shot('07-filtro');
    await tap(find.text('Aplicar'));
    await tap(find.byType(FloatingActionButton).hitTestable());
    await shot('08-registrar');
    final date = find.byIcon(Icons.calendar_today_outlined);
    if (date.evaluate().isNotEmpty) {
      await tester.ensureVisible(date.first);
      await tap(
        find.ancestor(of: date.first, matching: find.byType(ActionChip)),
      );
      await shot('09-calendario');
      await tap(find.text('Cancelar').last);
    }
    Navigator.of(tester.element(find.text('Guardar'))).pop();
    await tester.pumpAndSettle();

    await tab('Datos');
    await shot('10-datos');
    await tab('Informes');
    await shot('11-informes');
    for (var i = 1; i <= 5; i++) {
      await tester.drag(
        find.bySubtype<PageListView>().hitTestable().first,
        const Offset(0, -560),
      );
      await tester.pumpAndSettle();
      await shot('12-informes-abajo-$i');
    }
    await tab('Ajustes');
    await shot('13-ajustes');
    await tester.drag(
      find.bySubtype<PageListView>().hitTestable().first,
      const Offset(0, -130),
    );
    await tester.pumpAndSettle();
    await shot('13-ajustes-vidrio');
    await tester.drag(
      find.bySubtype<PageListView>().hitTestable().first,
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();
    await tap(find.text('Categorías'));
    await shot('14-categorias');
    await tap(find.byType(FloatingActionButton).hitTestable());
    await shot('14b-categoria-nueva');
    Navigator.of(tester.element(find.text('Crear'))).pop();
    await tester.pumpAndSettle();
    await tap(find.byType(BackButton).hitTestable());
    await tester.pumpAndSettle();
    await tap(find.text('Cuentas'));
    await shot('15-cuentas');
    await tap(find.byType(FloatingActionButton).hitTestable());
    await shot('16-agregar');
    Navigator.of(tester.element(find.text('Crear cuenta'))).pop();
    await tester.pumpAndSettle();
    await tap(find.text('Agregar tarjeta de crédito'));
    await tester.enterText(find.byKey(const Key('card-name')), 'Nu Mastercard');
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    await shot('17-tarjeta');
    await tester.ensureVisible(find.byKey(const Key('choose-institution')));
    await tap(find.byKey(const Key('choose-institution')));
    await shot('18-entidades');
    debugDisableShadows = true;
  });
}

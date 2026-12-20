// Genera imágenes de las pantallas de préstamos con datos inventados (D68). No es parte de la suite de pruebas:
//   flutter test tool/loans_preview_test.dart --dart-define=OUT=<carpeta>
// Opcional: --dart-define=DARK=true
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_loan_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_notifications.dart';
import '../test/helpers/fake_security.dart';
import '../test/helpers/home_scroll.dart';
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
    final loans = DriftLoanRepository(db, ledger);
    LoanInput loan(
      String name,
      int principal,
      InterestRate rate,
      int count, {
      int prior = 0,
      int insurance = 0,
      String? deposit,
    }) {
      final terms = LoanTerms(
        principal: cop(principal),
        rate: rate,
        termCount: count,
        installment: LoanRules.installmentFor(
          principal: cop(principal),
          rate: rate,
          count: count,
          insurance: cop(insurance),
        ),
        insurance: cop(insurance),
        firstDue: d(12, 15),
        priorPaidCount: prior,
      );
      return LoanInput(
        name: name,
        terms: terms,
        pending: LoanRules.pendingAfter(terms, prior),
        startDate: d(11, 10),
        depositAccountId: deposit,
      );
    }

    final first = await loans.create(
      loan(
        'Préstamo Bancolombia',
        10000000,
        const InterestRate(248000, InterestBasis.annual),
        36,
        insurance: 8500,
        deposit: bank,
      ),
    );
    await loans.create(
      loan(
        'Préstamo viejo',
        6000000,
        const InterestRate(19000, InterestBasis.monthly),
        24,
        prior: 14,
      ),
    );
    await loans.recordPayment(
      LoanPaymentInput(
        loanId: first,
        date: d(11, 20),
        amount: cop(395000),
        fromAccountId: bank,
        interest: cop(186300),
        insurance: cop(8500),
      ),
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

    Future<void> show(Finder finder) async {
      await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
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
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);

    final router = GoRouter.of(tester.element(find.byType(Scaffold).last));
    router.go(Routes.home);
    await tester.pumpAndSettle();
    final tile = find.text('Préstamo Bancolombia');
    await showOnHome(tester, tile);
    await show(tile);
    await shot('1-inicio');
    await tap(tile);
    await settleBackgroundTasks(tester);
    await tester.pumpAndSettle();
    await shot('2-prestamo');
    await tester.drag(find.bySubtype<ListView>().last, const Offset(0, -900));
    await tester.pumpAndSettle();
    await shot('3-prestamo-abajo');
    await tester.drag(find.bySubtype<ListView>().last, const Offset(0, 1500));
    await tester.pumpAndSettle();
    await tap(find.byKey(const Key('loan-pay')));
    await shot('4-pagar');
    Navigator.of(tester.element(find.text('Registrar pago'))).pop();
    await tester.pumpAndSettle();
    await tap(find.byKey(const Key('loan-extra')));
    await tester.enterText(
      find.byKey(const Key('loan-extra-amount')),
      '3000000',
    );
    await tester.pumpAndSettle();
    await shot('9-abono');
    Navigator.of(tester.element(find.text('Registrar abono'))).pop();
    await tester.pumpAndSettle();
    router.go(Routes.recurring);
    await tester.pumpAndSettle();
    await shot('10-recurrentes');
    await tester.drag(find.bySubtype<ListView>().last, const Offset(0, -700));
    await tester.pumpAndSettle();
    await shot('11-recurrentes-abajo');
    router.go(Routes.reports);
    await tester.pumpAndSettle();
    await tester.drag(find.bySubtype<ListView>().last, const Offset(0, -6000));
    await tester.pumpAndSettle();
    await shot('12-informes');
    router.go(Routes.accounts);
    await tester.pumpAndSettle();
    await show(find.byKey(const Key('add-loan')));
    await shot('5-cuentas');
    await tap(find.byKey(const Key('add-loan')));
    await shot('6-nuevo');
    Future<void> type(String key, String text) async {
      await show(find.byKey(Key(key)));
      await tester.enterText(find.byKey(Key(key)), text);
      await tester.pumpAndSettle();
    }

    await type('loan-name', 'Préstamo Davivienda');
    await type('loan-principal', '5000000');
    await type('loan-rate', '24,5');
    await type('loan-term', '24');
    await shot('7-nuevo-lleno');
    await show(find.byKey(const Key('loan-estimate')));
    await shot('8-nuevo-abajo');
    router.go(Routes.home);
    await tester.pumpAndSettle();
    debugDisableShadows = true;
  });
}

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int m, int day) => LocalDate(2026, m, day);

void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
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
    Future<void> expense(
      LocalDate date,
      int amount,
      String category, {
      String? account,
      int installments = 1,
    }) => ledger.record(
      ExpenseDraft(
        date: date,
        amount: cop(amount),
        accountId: account ?? bank,
        categoryId: cats[category]!,
        installments: installments,
      ),
    );
    await ledger.record(
      IncomeDraft(
        date: d(11, 1),
        amount: cop(3000000),
        accountId: bank,
        categoryId: cats['Trabajo']!,
      ),
    );
    await expense(d(11, 3), 200000, 'Alimentación');
    await expense(d(10, 3), 150000, 'Alimentación');
    await expense(d(11, 5), 600000, 'Compras', account: visa, installments: 3);
  });
  tearDown(() => db.close());

  Future<void> pumpReports(WidgetTester tester) async {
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
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    // La pestaña (el acceso rápido del inicio también dice "Informes").
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Informes'),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Key key) async {
    await tester.scrollUntilVisible(
      find.byKey(key),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('informes: totales, meses, categorías y cuotas', (tester) async {
    await pumpReports(tester);

    // 6 meses: ingresos 3.000.000; gastos 150 + 200 + 600 mil.
    final flows = find.byKey(const Key('report-flows'));
    expect(
      find.descendant(of: flows, matching: find.text(r'$3.000.000')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: flows, matching: find.text(r'$950.000')),
      findsOneWidget,
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('flows-readout'))).data,
      r'Noviembre 2026: ingresos $3.000.000 · gastos $800.000 · neto '
      r'$2.200.000',
    );
    // Tocar una barra de octubre cambia el detalle.
    final chart = find.descendant(
      of: flows,
      matching: find.byType(CustomPaint),
    );
    final box = tester.getRect(chart.last);
    // 6 meses (jun–nov): octubre es el 5.º.
    final slot = (box.width - 52) / 6;
    await tester.tapAt(Offset(box.left + 52 + slot * 4.5, box.center.dy));
    await tester.pumpAndSettle();
    expect(
      tester.widget<Text>(find.byKey(const Key('flows-readout'))).data,
      startsWith(r'Octubre 2026: ingresos $0 · gastos $150.000'),
    );
    // Vista de tabla.
    await tester.tap(
      find.descendant(of: flows, matching: find.byTooltip('Ver tabla')),
    );
    await tester.pumpAndSettle();
    expect(find.text('oct 26'), findsOneWidget);

    // Este mes.
    await tester.tap(find.text('Este mes'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: flows, matching: find.text(r'$800.000')),
      findsOneWidget,
    );

    await scrollTo(tester, const Key('report-categories'));
    final categories = find.byKey(const Key('report-categories'));
    expect(
      find.descendant(of: categories, matching: find.text('75 %')),
      findsOneWidget,
    );

    await scrollTo(tester, const Key('report-comparison'));
    expect(find.text('Noviembre 2026 frente a Octubre'), findsOneWidget);

    await scrollTo(tester, const Key('report-payment'));
    await tester.tap(find.text('Tarjetas'));
    await tester.pumpAndSettle();
    expect(find.text('Visa'), findsWidgets);

    await scrollTo(tester, const Key('report-installments'));
    // Quedan las 3 cuotas de $200.000 (dic, ene, feb).
    expect(
      find.descendant(
        of: find.byKey(const Key('report-installments')),
        matching: find.text(r'$600.000'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

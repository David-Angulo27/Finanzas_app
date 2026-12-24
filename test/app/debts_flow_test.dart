import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debt_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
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
final today = LocalDate(2026, 12, 23);

/// D105: el total "Deuda" de Inicio se desglosa y cada deuda con una persona
/// dice de qué cuenta salió el dinero y qué pasó después.
void main() {
  late AppDatabase db;
  late String lentToJuan;
  late String oweAna;

  setUp(() async {
    db = createTestDatabase();
    final ledger = DriftLedgerRepository(db);
    final debts = DriftDebtRepository(db, ledger);
    final banco = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Banco Uno',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    final billetera = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Billetera Dos',
        kind: AccountKind.wallet,
        currencyCode: 'COP',
        openingBalance: cop(50000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    final juan = await debts.createPerson(const PersonInput(name: 'Juan'));
    final ana = await debts.createPerson(const PersonInput(name: 'Ana'));
    lentToJuan = await debts.createDebt(
      DebtInput(
        personId: juan,
        direction: DebtDirection.owedToMe,
        amount: cop(100000),
        date: LocalDate(2026, 12, 3),
        description: 'Arreglo de la moto',
        accountId: banco,
      ),
    );
    await ledger.record(
      DebtPaymentDraft(
        date: LocalDate(2026, 12, 10),
        amount: cop(30000),
        accountId: billetera,
        debtId: lentToJuan,
      ),
    );
    oweAna = await debts.createDebt(
      DebtInput(
        personId: ana,
        direction: DebtDirection.iOwe,
        amount: cop(40000),
        date: LocalDate(2026, 12, 1),
        description: 'Boletas',
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> pumpHome(WidgetTester tester) async {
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
            FixedClock(DateTime(2026, 12, 23, 10)),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
  }

  testWidgets('"Deuda" de Inicio abre el desglose con el mismo total', (
    tester,
  ) async {
    await pumpHome(tester);

    // El total sigue en Inicio, igual que antes.
    expect(find.byKey(const Key('hero-debt')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('hero-debt')),
        matching: find.text(r'$40.000'),
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('hero-debt')));
    await settleBackgroundTasks(tester);

    expect(find.text('Deudas'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const Key('debts-total-COP')),
        matching: find.text(r'$40.000'),
      ),
      findsOneWidget,
    );
    final ana = find.byKey(Key('debts-item-$oweAna'));
    expect(ana, findsOneWidget);
    expect(
      find.descendant(
        of: ana,
        matching: find.textContaining('Ya existía, no movió dinero'),
      ),
      findsOneWidget,
    );

    // "Me deben": Juan, con la cuenta de donde salió el dinero.
    await tester.tap(find.text('Me deben'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const Key('debts-total-COP')),
        matching: find.text(r'$70.000'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(Key('debts-item-$lentToJuan')),
        matching: find.textContaining('Salió de Banco Uno'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('la deuda muestra con quién, el origen y su historial', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('hero-receivable')));
    await settleBackgroundTasks(tester);
    await tester.tap(find.byKey(Key('debts-item-$lentToJuan')));
    await settleBackgroundTasks(tester);

    expect(find.text('Arreglo de la moto'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(const Key('debt-detail-pending')),
        matching: find.text(r'$70.000'),
      ),
      findsOneWidget,
    );
    expect(find.text(r'Pagado $30.000 de $100.000'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('debt-detail-person')),
        matching: find.text('Juan'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const Key('debt-detail-origin')),
        matching: find.textContaining('Salió de Banco Uno'),
      ),
      findsOneWidget,
    );

    final history = find.byKey(const Key('debt-detail-history'));
    await tester.scrollUntilVisible(
      history,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: history, matching: find.text('Le prestaste')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: history, matching: find.text('Te pagó')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: history,
        matching: find.textContaining('entró a Billetera Dos'),
      ),
      findsOneWidget,
    );

    // Con quién abre la persona, con la misma deuda.
    await tester.scrollUntilVisible(
      find.byKey(const Key('debt-detail-person')),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.byKey(const Key('debt-detail-person')));
    await settleBackgroundTasks(tester);
    expect(find.text(r'Te debe $70.000'), findsOneWidget);
  });

  testWidgets('desde la persona, tocar la deuda abre su pantalla', (
    tester,
  ) async {
    await pumpHome(tester);
    await tester.tap(find.byKey(const Key('hero-debt')));
    await settleBackgroundTasks(tester);
    await tester.tap(find.byKey(Key('debts-item-$oweAna')));
    await settleBackgroundTasks(tester);
    await tester.tap(find.byKey(const Key('debt-detail-person')));
    await settleBackgroundTasks(tester);

    await tester.tap(find.text('Boletas'));
    await settleBackgroundTasks(tester);

    expect(find.byKey(const Key('debt-detail-hero')), findsOneWidget);
    expect(find.text('Le debes'), findsOneWidget);
    // Editar sigue a mano, desde la pantalla de la deuda.
    await tester.tap(find.byKey(const Key('debt-detail-edit')));
    await tester.pumpAndSettle();
    expect(find.text('Editar deuda'), findsOneWidget);
  });
}

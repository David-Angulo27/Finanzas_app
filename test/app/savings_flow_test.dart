import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_recurring_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');

/// Aporte fijo a ahorros (D101): se crea en Recurrentes, espera en "Por
/// confirmar" y al confirmarlo pasa el dinero a la cuenta de ahorro.
void main() {
  late AppDatabase db;
  late String bank;
  late String piggy;

  setUp(() async {
    db = createTestDatabase();
    final accounts = DriftAccountRepository(db);
    bank = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(500000),
        openingDate: LocalDate(2027, 1, 1),
      ),
    );
    piggy = await accounts.create(
      AccountInput(
        name: 'Bolsillo ahorro',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(0),
        openingDate: LocalDate(2027, 1, 1),
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> openRecurring(WidgetTester tester) async {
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
            FixedClock(DateTime(2027, 1, 15, 10)),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    await tester.tap(find.byKey(const Key('quick-recurring')));
    await tester.pumpAndSettle();
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<Money> balanceOf(String id) async => (await DriftAccountRepository(
    db,
  ).watchBalances().first).firstWhere((b) => b.account.id == id).balance;

  testWidgets('crear un aporte, verlo explicado y confirmarlo', (tester) async {
    await openRecurring(tester);

    await tapVisible(tester, find.byKey(const Key('new-savings')));
    expect(find.text('Nuevo aporte a ahorros'), findsWidgets);
    expect(find.text('Registrar automáticamente'), findsNothing);

    await tester.enterText(find.byKey(const Key('recurring-amount')), '100000');
    await tester.enterText(
      find.byKey(const Key('recurring-description')),
      'Fondo de emergencia',
    );
    final fields = find.byType(DropdownButtonFormField<String>);
    await tapVisible(tester, fields.at(0));
    await tester.tap(find.text('Bancolombia').last);
    await tester.pumpAndSettle();
    await tapVisible(tester, fields.at(1));
    await tester.tap(find.text('Bolsillo ahorro').last);
    await tester.pumpAndSettle();

    // Solo semanal, quincenal o mensual.
    await tapVisible(
      tester,
      find.byType(DropdownButtonFormField<RecurrenceFrequency>),
    );
    expect(find.text('Quincenal (15 y fin de mes)'), findsWidgets);
    expect(find.text('Anual'), findsNothing);
    await tester.tap(find.text('Mensual').last);
    await tester.pumpAndSettle();

    final explanation = find.byKey(const Key('savings-explanation'));
    await tester.ensureVisible(explanation);
    expect(
      find.descendant(
        of: explanation,
        matching: find.textContaining('100.000'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: explanation,
        matching: find.textContaining(
          'Sale de Bancolombia y se guarda en '
          'Bolsillo ahorro',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: explanation,
        matching: find.textContaining('Nada se descuenta solo'),
      ),
      findsOneWidget,
    );

    await tapVisible(tester, find.text('Crear'));
    await settleBackgroundTasks(tester);

    // Guardado, pero ningún saldo cambió.
    final rule = (await DriftRecurringRepository(
      db,
      DriftLedgerRepository(db),
    ).watchRules().first).single;
    expect(rule.isSavings, isTrue);
    expect(find.byKey(Key('savings-${rule.id}')), findsOneWidget);
    expect(await balanceOf(bank), cop(500000));

    // Hoy toca: espera en "Por confirmar".
    expect(find.text('Por confirmar'), findsOneWidget);
    await tester.tap(find.text('Fondo de emergencia').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('occurrence-savings-note')), findsOneWidget);
    expect(find.text('Omitir este aporte'), findsOneWidget);
    await tester.tap(find.byKey(const Key('occurrence-confirm')));
    await settleBackgroundTasks(tester);

    expect(find.textContaining('Aporte confirmado'), findsOneWidget);
    expect(await balanceOf(bank), cop(400000));
    expect(await balanceOf(piggy), cop(100000));
    expect(find.text('Por confirmar'), findsNothing);
  });
}

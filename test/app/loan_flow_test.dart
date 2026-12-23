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
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_calendar.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 12, 10);

void main() {
  late AppDatabase db;
  late String bank;

  setUp(() async {
    db = createTestDatabase();
    await fundCash(db, 500000);
    bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(500000),
        openingDate: today,
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> createLoan() =>
      DriftLoanRepository(db, DriftLedgerRepository(db)).create(
        LoanInput(
          name: 'Libre inversión',
          terms: LoanTerms(
            principal: cop(1000000),
            rate: const InterestRate(10000, InterestBasis.monthly),
            termCount: 3,
            installment: cop(342022),
            insurance: cop(2000),
            firstDue: LocalDate(2027, 1, 10),
          ),
          pending: cop(1000000),
          startDate: today,
          depositAccountId: bank,
        ),
      );

  Future<void> pumpHome(
    WidgetTester tester, {
    DateTime? now,
    FakeCalendarBridge? calendar,
  }) async {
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
            FixedClock(now ?? DateTime(2026, 12, 10, 10)),
          ),
          calendarBridgeProvider.overrideWithValue(
            calendar ?? FakeCalendarBridge(available: false),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
  }

  Future<void> openLoan(WidgetTester tester) async {
    final tile = find.text('Libre inversión');
    await showOnHome(tester, tile);
    await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(tile);
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String key, String text) async {
    final field = find.byKey(Key(key));
    await tester.ensureVisible(field);
    await tester.pumpAndSettle();
    await tester.enterText(field, text);
    await tester.pumpAndSettle();
  }

  String text(WidgetTester tester, String key) => tester
      .widget<TextField>(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(TextField),
        ),
      )
      .controller!
      .text;

  testWidgets('crear un préstamo: la app calcula la cuota y el dinero entra', (
    tester,
  ) async {
    await pumpHome(tester);
    await showOnHome(tester, find.text('Administrar'));
    await tester.tap(find.text('Administrar'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('add-loan')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-loan')));
    await tester.pumpAndSettle();

    await tester.enterText(
      find.byKey(const Key('loan-name')),
      'Libre inversión',
    );
    await type(tester, 'loan-principal', '10000000');
    await type(tester, 'loan-rate', '2');
    await tester.ensureVisible(find.byKey(const Key('loan-basis-annual')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Efectiva anual (E.A.)'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mensual').last);
    await tester.pumpAndSettle();
    await type(tester, 'loan-term', '12');
    expect(text(tester, 'loan-installment'), '945.596');
    await type(tester, 'loan-insurance', '4404');
    expect(text(tester, 'loan-installment'), '950.000');
    expect(find.textContaining('intereses.'), findsWidgets);

    final deposit = find.byKey(const Key('loan-deposit'));
    await tester.ensureVisible(deposit);
    await tester.pumpAndSettle();
    await tester.tap(deposit);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bancolombia').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crear préstamo'));
    await tester.pumpAndSettle();

    // Abre el préstamo, con su plan de pagos.
    expect(find.text('Te falta por pagar'), findsOneWidget);
    expect(find.text(r'$10.000.000'), findsWidgets);
    expect(find.text('Cuota 1 de 12'), findsOneWidget);
    await tester.drag(find.bySubtype<ListView>(), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(find.text('Ver las 12 cuotas'), findsOneWidget);
  });

  testWidgets('la cuota se agrega al calendario, sin monto salvo que se '
      'pida (D98)', (tester) async {
    await createLoan();
    final calendar = FakeCalendarBridge();
    await pumpHome(tester, calendar: calendar);
    await openLoan(tester);
    final button = find.byKey(const Key('loan-calendar'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.textContaining('Cada mes, hasta el 10 mar'), findsOneWidget);
    await tester.tap(find.byKey(const Key('open-calendar')));
    await tester.pumpAndSettle();
    final event = calendar.events.single;
    expect(event.title, 'Cuota: Libre inversión');
    expect(event.description, isNot(contains('Monto')));
    expect(event.recurrence?.toRRule(), contains('UNTIL=20270310'));
  });

  testWidgets('pagar una cuota desde Inicio y corregirla', (tester) async {
    await createLoan();
    await pumpHome(tester);
    await showOnHome(tester, find.text('Préstamos'));
    expect(find.textContaining('Cuota 1 de 3'), findsOneWidget);
    await openLoan(tester);

    await tester.tap(find.byKey(const Key('loan-pay')));
    await tester.pumpAndSettle();
    expect(text(tester, 'loan-payment-amount'), '342.022');
    expect(text(tester, 'loan-payment-interest'), '10.000');
    expect(text(tester, 'loan-payment-insurance'), '2.000');
    expect(
      find.textContaining(r'$330.022 bajan tu deuda y $12.000 son gasto'),
      findsOneWidget,
    );
    await tester.tap(find.text('Registrar pago'));
    await tester.pumpAndSettle();
    expect(find.text('Cuota 2 de 3'), findsOneWidget);
    expect(find.text(r'$669.978'), findsWidgets);

    // Tocar el movimiento abre la cuota para corregirla.
    await tester.drag(find.bySubtype<ListView>(), const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining(r'$12.000 de intereses'));
    await tester.pumpAndSettle();
    expect(find.text('Cuota de Libre inversión'), findsOneWidget);
    await type(tester, 'loan-payment-interest', '12000');
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    await tester.drag(find.bySubtype<ListView>(), const Offset(0, 1500));
    await tester.pumpAndSettle();
    expect(find.text(r'$671.978'), findsWidgets);
  });

  testWidgets('elegir la fecha del pago no vuelve a abrir el teclado', (
    tester,
  ) async {
    await createLoan();
    await pumpHome(tester);
    await openLoan(tester);
    await tester.tap(find.byKey(const Key('loan-pay')));
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byKey(const Key('loan-payment-amount')));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tap(find.byIcon(Icons.calendar_today_outlined).last);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
    await tester.tap(
      find
          .descendant(
            of: find.byType(DatePickerDialog),
            matching: find.byType(TextButton),
          )
          .last,
    );
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(tester.testTextInput.isVisible, isFalse);
  });

  testWidgets('pagar de más explica el problema', (tester) async {
    await createLoan();
    await pumpHome(tester);
    await openLoan(tester);
    await tester.tap(find.byKey(const Key('loan-pay')));
    await tester.pumpAndSettle();
    await type(tester, 'loan-payment-amount', '1500000');
    expect(find.textContaining('Es más de lo que debes'), findsOneWidget);
    await tester.tap(find.text('Registrar pago'));
    await tester.pumpAndSettle();
    expect(find.textContaining('más de capital'), findsOneWidget);
  });

  testWidgets('un préstamo no se ofrece para pagar un gasto', (tester) async {
    await createLoan();
    await pumpHome(tester);
    await tester.tap(find.text('Registrar'));
    await tester.pumpAndSettle();
    expect(find.text('Libre inversión'), findsNothing);
  });

  testWidgets('abonar a capital: compara las dos opciones y baja la cuota', (
    tester,
  ) async {
    await createLoan();
    await pumpHome(tester);
    await openLoan(tester);
    await tester.tap(find.byKey(const Key('loan-extra')));
    await tester.pumpAndSettle();
    await type(tester, 'loan-extra-amount', '400000');
    expect(find.textContaining('una cuota menos'), findsOneWidget);
    expect(
      find.textContaining(r'Tu cuota baja de $342.022 a $206.013'),
      findsOneWidget,
    );
    expect(find.textContaining('Te ahorras unos'), findsNWidgets(2));
    final lower = find.byKey(const Key('loan-extra-lowerInstallment'));
    await tester.ensureVisible(lower);
    await tester.pumpAndSettle();
    await tester.tap(lower);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Registrar abono'));
    await tester.pumpAndSettle();
    expect(find.text(r'$600.000'), findsWidgets);
    expect(find.text(r'$206.013'), findsWidgets);
    expect(find.text('Cuota 1 de 3'), findsOneWidget);

    // Se abre para corregirlo como abono, no como cuota.
    final movement = find.text('Abono a capital');
    await tester.drag(find.bySubtype<ListView>(), const Offset(0, -900));
    await tester.pumpAndSettle();
    await tester.tap(movement.last);
    await tester.pumpAndSettle();
    expect(find.text('Abono a Libre inversión'), findsOneWidget);
    expect(text(tester, 'loan-extra-amount'), '400.000');
    expect(text(tester, 'loan-extra-installment'), '206.013');
  });

  group('préstamos en Inicio (D99)', () {
    testWidgets('sin préstamos, se agrega desde Inicio', (tester) async {
      await pumpHome(tester);
      final add = find.byKey(const Key('home-add-loan'));
      await showOnHome(tester, add);
      await tester.tap(add);
      await tester.pumpAndSettle();
      // El mismo editor de Cuentas.
      expect(find.text('Nuevo préstamo'), findsOneWidget);
    });

    testWidgets('con préstamos: el total y la cuota vencida, sin duplicar '
        'la deuda', (tester) async {
      await createLoan();
      await pumpHome(tester, now: DateTime(2027, 1, 12, 10));
      final total = find.byKey(const Key('home-loans-total'));
      await showOnHome(tester, total);
      expect(
        find.descendant(
          of: total,
          matching: find.text(r'Debes $1.000.000 en 1 préstamo'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const Key('home-add-loan')), findsNothing);
      final loanId = (await tester.runAsync(
        () => DriftLoanRepository(
          db,
          DriftLedgerRepository(db),
        ).watchLoans().first,
      ))!.single.id;
      expect(find.byKey(Key('home-loan-overdue-$loanId')), findsOneWidget);
      expect(find.text('Cuota vencida'), findsOneWidget);
    });
  });

  testWidgets('por confirmar: la cuota vencida se paga desde Inicio', (
    tester,
  ) async {
    await createLoan();
    await pumpHome(tester, now: DateTime(2027, 1, 12, 10));
    await showOnHome(tester, find.text('Por confirmar (1)'));
    final pay = find.widgetWithText(FilledButton, r'$342.022');
    await Scrollable.ensureVisible(tester.element(pay), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(pay);
    await tester.pumpAndSettle();
    expect(find.text('Pagar Libre inversión'), findsOneWidget);
    expect(find.textContaining('Cuota 1 de 3 · venció'), findsOneWidget);
    await tester.tap(find.text('Registrar pago'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Por confirmar'), findsNothing);
  });

  testWidgets('en Recurrentes se marca esencial o flexible', (tester) async {
    await createLoan();
    await pumpHome(tester);
    GoRouter.of(tester.element(find.byType(Scaffold).last))
        .go(Routes.recurring);
    await tester.pumpAndSettle();
    expect(
      find.textContaining(r'Incluye $342.022 de cuotas de préstamos'),
      findsOneWidget,
    );
    final tile = find.text('Libre inversión');
    // Debajo de las reglas y los aportes a ahorros (D101).
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await Scrollable.ensureVisible(tester.element(tile), alignment: 0.5);
    await tester.pumpAndSettle();
    expect(find.textContaining('Cuota 1 de 3'), findsOneWidget);
    expect(find.textContaining('· Esencial'), findsOneWidget);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('recurring-priority')),
        matching: find.text('Flexible'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver el préstamo'));
    await tester.pumpAndSettle();
    expect(find.text('Te falta por pagar'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.arrow_back).last);
    await tester.pumpAndSettle();
    expect(find.textContaining('· Flexible'), findsOneWidget);
  });

  testWidgets('Informes muestra los préstamos', (tester) async {
    await createLoan();
    await pumpHome(tester);
    await tester.tap(find.text('Informes').last);
    await tester.pumpAndSettle();
    final card = find.byKey(const Key('report-loans'));
    await tester.scrollUntilVisible(
      card,
      500,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: card, matching: find.text(r'$1.000.000')),
      findsNWidgets(2),
    );
    expect(
      find.descendant(
        of: card,
        matching: find.textContaining('terminas en marzo'),
      ),
      findsOneWidget,
    );
  });
}

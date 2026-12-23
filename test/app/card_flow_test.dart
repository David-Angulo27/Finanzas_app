import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/emoji_finder.dart';

import '../helpers/fake_calendar.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
    await fundCash(db, 500000);
    await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.bank,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: today,
      ),
    );
    // Corte el 30, pago el 15: la primera cuota vence el 15 de diciembre.
    await DriftCardRepository(db, DriftLedgerRepository(db)).create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: cop(3000000),
        currentDebt: cop(0),
        openingDate: today,
        statementDay: 30,
        dueDay: 15,
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> pumpHome(
    WidgetTester tester, {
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
            FixedClock(DateTime(2026, 11, 26, 10)),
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

  testWidgets('registrar un avance: simulación, sección Avances y '
      'Recurrentes (D100)', (tester) async {
    final calendar = FakeCalendarBridge();
    await pumpHome(tester, calendar: calendar);
    await showOnHome(tester, find.text('Visa'));
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    final add = find.byKey(const Key('add-advance'));
    await tester.ensureVisible(add);
    await tester.pumpAndSettle();
    await tester.tap(add);
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('advance-amount')), '600000');
    await tester.enterText(find.byKey(const Key('advance-installments')), '6');
    await tester.enterText(find.byKey(const Key('advance-fee')), '15000');
    await tester.pumpAndSettle();
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();
    final simulation = find.byKey(const Key('advance-simulation'));
    await tester.ensureVisible(simulation);
    await tester.pumpAndSettle();
    // 6 cuotas de $100.000 sin intereses, más la comisión.
    expect(
      find.descendant(of: simulation, matching: find.text(r'$615.000')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const Key('advance-save')));
    await tester.pumpAndSettle();

    final section = find.byKey(const Key('card-advances'));
    await tester.ensureVisible(section);
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: section, matching: find.text('Avance')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: section, matching: find.textContaining('0/6 cuotas')),
      findsOneWidget,
    );
    // La deuda incluye la comisión cobrada por la tarjeta.
    expect(find.text(r'$615.000'), findsWidgets);

    // Las cuotas, en el calendario desde la tarjeta.
    await tester.tap(
      find.descendant(of: section, matching: find.text('Avance')),
    );
    await tester.pumpAndSettle();
    final toCalendar = find.textContaining('Agregar al calendario').last;
    await tester.ensureVisible(toCalendar);
    await tester.pumpAndSettle();
    await tester.tap(toCalendar);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('open-calendar')));
    await tester.pumpAndSettle();
    expect(calendar.events.single.title, 'Cuota: Avance');
  });

  testWidgets('el día de pago se agrega al calendario, sin monto (D98)', (
    tester,
  ) async {
    final calendar = FakeCalendarBridge();
    await pumpHome(tester, calendar: calendar);
    await showOnHome(tester, find.text('Visa'));
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('card-calendar'));
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    // La deuda cambia cada mes: no se ofrece el monto.
    expect(find.byKey(const Key('calendar-amount')), findsNothing);
    await tester.tap(find.byKey(const Key('open-calendar')));
    await tester.pumpAndSettle();
    final event = calendar.events.single;
    expect(event.title, 'Pago: Visa');
    expect(event.date, LocalDate(2026, 12, 15));
    expect(event.recurrence?.toRRule(), 'FREQ=MONTHLY;BYMONTHDAY=15');
  });

  testWidgets('comprar a 12 cuotas y pagar la primera desde la tarjeta', (
    tester,
  ) async {
    await pumpHome(tester);
    await showOnHome(tester, find.text('Visa'));
    expect(find.text('Tarjetas de crédito'), findsOneWidget);

    // Inicio → tarjeta.
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    expect(find.text('Compras a cuotas'), findsOneWidget);

    // Compra: la tarjeta ya viene seleccionada.
    await tester.tap(find.text('Compra'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '1200000');
    await tester.enterText(find.byKey(const Key('description')), 'Televisor');
    await tester.tap(findEmojiText('🛍️ Compras'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('installments')), '12');
    await tester.pumpAndSettle();
    expect(find.textContaining(r'$100.000 por cuota'), findsOneWidget);
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // Deuda por el total; el dinero disponible no cambia.
    expect(find.text(r'$1.200.000'), findsWidgets);
    expect(find.textContaining('0/12 cuotas'), findsOneWidget);

    // Pagar: se sugiere solo la primera cuota y queda marcada.
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();
    expect(find.textContaining('cuota 1/12'), findsOneWidget);
    await tester.tap(find.text('Registrar pago'));
    await tester.pumpAndSettle();

    expect(find.textContaining('1/12 cuotas'), findsOneWidget);
    expect(find.text(r'$1.100.000'), findsWidgets);
  });
}

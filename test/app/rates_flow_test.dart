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
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/emoji_finder.dart';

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
    await fundCash(db, 1000000);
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
            FixedClock(DateTime(2026, 11, 26, 10)),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
  }

  Future<void> show(WidgetTester tester, Finder finder) async {
    await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
    await tester.pumpAndSettle();
  }

  Finder field(String key) => find.byKey(Key(key)).hitTestable();

  String textOf(WidgetTester tester, String key) => tester
      .widget<EditableText>(
        find.descendant(
          of: find.byKey(Key(key)),
          matching: find.byType(EditableText),
        ),
      )
      .controller
      .text;

  /// Abre la tarjeta desde Inicio.
  Future<void> openCard(WidgetTester tester) async {
    await pumpHome(tester);
    await showOnHome(tester, find.text('Visa'));
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
  }

  testWidgets('una compra en dólares a cuotas, con intereses desde un mes', (
    tester,
  ) async {
    await openCard(tester);
    await tester.tap(find.text('Compra'));
    await tester.pumpAndSettle();

    // En pesos no se pide nada más.
    expect(find.byKey(const Key('exchange-rate')), findsNothing);
    await tester.enterText(find.byKey(const Key('description')), 'Portátil');
    await tester.tap(find.byKey(const Key('currency-selector')));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('USD ·').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('amount')), '300');
    await tester.enterText(find.byKey(const Key('exchange-rate')), '4000');
    await tester.pumpAndSettle();
    expect(textOf(tester, 'exchange-total'), '1.200.000');
    // El banco cobró otra cosa: la tasa sale del total.
    await tester.enterText(find.byKey(const Key('exchange-total')), '1260000');
    await tester.pumpAndSettle();
    expect(textOf(tester, 'exchange-rate'), '4.200');

    await show(tester, findEmojiText('🛍️ Compras'));
    await tester.tap(findEmojiText('🛍️ Compras'));
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const Key('installments')));
    await tester.enterText(field('installments'), '3');
    await tester.pumpAndSettle();
    expect(find.textContaining('sin intereses'), findsOneWidget);
    await show(tester, find.text('Con interés'));
    await tester.tap(find.text('Con interés'));
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const Key('terms-rate')));
    await tester.enterText(field('terms-rate'), '2');
    await tester.pumpAndSettle();
    final from = find.textContaining('Cuota 1 · dic').hitTestable();
    await show(tester, find.byKey(const ValueKey('terms-from-1-3')));
    await tester.tap(from);
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Cuota 2 · ene').last);
    await tester.pumpAndSettle();
    await show(tester, find.byKey(const Key('terms-note')));
    await tester.enterText(field('terms-note'), 'El primer mes sin intereses');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();

    // La deuda está en pesos y no incluye los intereses.
    expect(find.text(r'$1.260.000'), findsWidgets);
    final plan = find.textContaining('0/3 cuotas');
    await show(tester, plan);
    await tester.tap(plan);
    await tester.pumpAndSettle();
    final terms = find.textContaining('2 % mensual desde la cuota 2');
    expect(terms, findsOneWidget);
    expect(find.text('El primer mes sin intereses'), findsOneWidget);

    // Y se pueden quitar.
    await show(tester, terms);
    await tester.tap(terms);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tasa cero'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(find.text('Tasa cero'), findsOneWidget);
  });

  testWidgets('al pagar la tarjeta se registran los intereses', (tester) async {
    final ledger = DriftLedgerRepository(db);
    await tester.runAsync(() async {
      final cards = await DriftCardRepository(db, ledger).watchCards().first;
      final categories = await DriftCategoryRepository(db).watchAll().first;
      await ledger.record(
        ExpenseDraft(
          date: today,
          amount: cop(900000),
          accountId: cards.single.account.id,
          categoryId: categories.firstWhere((c) => c.name == 'Compras').id,
          installments: 3,
          terms: const InstallmentTerms(
            rate: InterestRate(20000, InterestBasis.monthly),
          ),
        ),
      );
    });
    await openCard(tester);
    expect(find.textContaining(r'unos $18.000 de intereses'), findsWidgets);
    await tester.tap(find.text('Pagar'));
    await tester.pumpAndSettle();
    expect(textOf(tester, 'payment-interest-amount'), '18.000');
    await tester.tap(find.text('Registrar pago'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1/3 cuotas'), findsOneWidget);
    final fees = (await tester.runAsync(
      () => ledger.watchTransactions().first,
    ))!.where((t) => t.type == TransactionType.cardFee);
    expect(fees.single.amount, cop(18000));
  });

  testWidgets('tasas guardadas: agregar y borrar', (tester) async {
    await pumpHome(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await tester.pumpAndSettle();
    final tile = find.text('Tasas guardadas');
    await tester.scrollUntilVisible(
      tile,
      200,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    await show(tester, tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.text('Todavía no hay.'), findsNWidgets(2));

    await tester.tap(find.byKey(const Key('add-exchange-rate')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-exchange-rate')), '4100');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text(r'1 USD = $4.100'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add-interest-rate')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('new-interest-rate')), '1,85');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('1,85 % mensual'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline).first);
    await tester.pumpAndSettle();
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(find.text(r'1 USD = $4.100'), findsNothing);
    expect(find.text('1,85 % mensual'), findsOneWidget);
  });
}

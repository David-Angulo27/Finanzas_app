import 'dart:io';

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_attachment_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_debt_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_loan_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/debts/debt.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../helpers/achievements.dart';
import '../helpers/attachment_fakes.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

/// Compartir (D88): desde un movimiento, un gasto compartido y una deuda,
/// siempre con vista previa. Lo que se envía no lleva la cuenta, el banco ni
/// la tarjeta, y los comprobantes solo van si se marcan.
void main() {
  late AppDatabase db;
  late Directory root;
  late Directory dir;
  late FakeSharer sharer;
  late String lunch;
  late String ana;
  late String debtId;
  late String visa;
  late String loanId;

  setUp(() async {
    db = createTestDatabase();
    root = Directory.systemTemp.createTempSync('flujo_compartir');
    dir = Directory(p.join(root.path, 'comprobantes'))..createSync();
    sharer = FakeSharer();
    final bank = await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Bancolombia Ahorros',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: LocalDate(2026, 1, 1),
        lastDigits: '7788',
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    final food = cats.firstWhere((c) => c.name == 'Alimentación').id;
    final ledger = DriftLedgerRepository(db);
    lunch = await ledger.record(
      ExpenseDraft(
        date: today,
        amount: cop(95500),
        accountId: bank,
        categoryId: food,
        description: 'Almuerzo',
      ),
    );
    final picked = Directory(p.join(root.path, 'elegidos'))..createSync();
    await DriftAttachmentRepository(
      db,
      () async => dir,
    ).add(lunch, pickedFile(picked, name: 'factura.jpg', bytes: onePixelPng));

    final debts = DriftDebtRepository(db, ledger);
    ana = await debts.createPerson(const PersonInput(name: 'Ana'));
    final luis = await debts.createPerson(const PersonInput(name: 'Luis'));
    await ledger.record(
      SharedExpenseDraft(
        date: today,
        amount: cop(90000),
        categoryId: food,
        paidByAccountId: bank,
        description: 'Cena',
        parts: [
          SharedPart(share: cop(30000), isPayer: true),
          SharedPart(personId: ana, personName: 'Ana', share: cop(30000)),
          SharedPart(personId: luis, personName: 'Luis', share: cop(30000)),
        ],
      ),
    );
    debtId = await debts.createDebt(
      DebtInput(
        personId: ana,
        direction: DebtDirection.owedToMe,
        amount: cop(200000),
        date: today.addDays(-20),
        description: 'Arreglo del carro',
        accountId: bank,
      ),
    );
    await ledger.record(
      DebtPaymentDraft(
        date: today.addDays(-3),
        amount: cop(50000),
        accountId: bank,
        debtId: debtId,
      ),
    );
  });
  setUp(() async {
    // Una compra de \$1.200.000 a 12 cuotas con una tarjeta del banco, y un
    // préstamo del banco: lo que se comparte no nombra ni la una ni el otro.
    final ledger = DriftLedgerRepository(db);
    visa = await DriftCardRepository(db, ledger).create(
      CardInput(
        name: 'Visa Bancolombia',
        currencyCode: 'COP',
        creditLimit: cop(3000000),
        currentDebt: cop(0),
        openingDate: today,
        statementDay: 30,
        dueDay: 15,
        institution: 'Bancolombia',
        lastDigits: '4501',
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    await ledger.record(
      ExpenseDraft(
        date: today,
        amount: cop(1200000),
        accountId: visa,
        categoryId: cats.firstWhere((c) => c.name == 'Compras').id,
        description: 'Televisor',
        installments: 12,
      ),
    );
    loanId = await DriftLoanRepository(db, ledger).create(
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
        institution: 'Bancolombia',
      ),
    );
  });
  tearDown(() async {
    await db.close().timeout(const Duration(seconds: 5), onTimeout: () {});
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Windows puede tardar en soltar un archivo.
    }
  });

  /// Deja avanzar lo que de verdad es asíncrono (la imagen, los archivos).
  Future<void> until(WidgetTester tester, bool Function() isDone) async {
    for (var i = 0; i < 300 && !isDone(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
    expect(isDone(), isTrue);
    await tester.pumpAndSettle();
  }

  Future<void> pumpApp(WidgetTester tester) async {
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
          attachmentDirectoryProvider.overrideWithValue(() async => dir),
          cacheDirectoryProvider.overrideWithValue(
            () async => Directory(p.join(root.path, 'cache')),
          ),
          fileSharerProvider.overrideWithValue(sharer),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
  }

  Future<void> go(WidgetTester tester, String route) async {
    ProviderScope.containerOf(tester.element(find.byType(FinanzasApp)))
        .read(routerProvider)
        .go(route);
    await tester.pumpAndSettle();
  }

  Future<void> openShare(WidgetTester tester, String title) async {
    await go(tester, Routes.transactions);
    await tester.longPress(find.text(title));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const Key('quick-share')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('quick-share')));
    // Una compra a cuotas busca antes su plan en la base de datos.
    await until(
      tester,
      () => find.byKey(const Key('share-card')).evaluate().isNotEmpty,
    );
  }

  Future<void> send(WidgetTester tester) async {
    final before = sharer.summaries.length;
    await tester.ensureVisible(find.byKey(const Key('share-send')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('share-send')));
    await until(tester, () => sharer.summaries.length > before);
  }

  void expectNoAccount(String? text) {
    for (final word in [
      'Bancolombia',
      'Ahorros',
      '7788',
      'Visa',
      '4501',
      '%',
    ]) {
      expect(text, isNot(contains(word)));
    }
  }

  testWidgets('al abrir la app se borra la imagen del último resumen', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(sharer.cleared, greaterThan(0));
  });

  testWidgets('un movimiento: vista previa, texto sin la nota y comprobante '
      'solo si se marca', (tester) async {
    await pumpApp(tester);
    await openShare(tester, 'Almuerzo');

    // La imagen es lo primero que se ve, con su título y su leyenda.
    expect(find.byKey(const Key('share-card')), findsOneWidget);
    expect(find.text('Resumen Hoymoni'), findsOneWidget);
    expect(
      find.text('Generado con Hoymoni · No es un comprobante de pago'),
      findsOneWidget,
    );
    expect(find.text('Almuerzo'), findsWidgets);
    expect(find.text('Bancolombia Ahorros'), findsNothing);

    await tester.tap(find.byKey(const Key('share-format-text')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('share-show-note')));
    await tester.pumpAndSettle();
    final shown = tester
        .widget<SelectableText>(find.byKey(const Key('share-text')))
        .data;
    await send(tester);

    final first = sharer.summaries.single;
    expect(first.text, shown, reason: 'se envía lo que se vio');
    expect(first.text, contains(r'Monto: $95.500'));
    expect(first.text, isNot(contains('Almuerzo')));
    expectNoAccount(first.text);
    expect(first.image, isFalse);
    expect(first.files, isEmpty);

    // El comprobante va solo si se marca.
    final attachment = find.byWidgetPredicate(
      (w) =>
          w is CheckboxListTile &&
          (w.key! as ValueKey<String>).value.startsWith('share-attachment-'),
    );
    await tester.ensureVisible(attachment);
    await tester.tap(attachment);
    await tester.pumpAndSettle();
    await send(tester);
    expect(sharer.summaries.last.files, ['factura.jpg']);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.shared), 1);
  });

  testWidgets('como imagen se envía la tarjeta, sin texto', (tester) async {
    await pumpApp(tester);
    await openShare(tester, 'Almuerzo');
    await send(tester);
    final sent = sharer.summaries.single;
    expect(sent.image, isTrue);
    expect(sent.text, isNull);
    expect(sent.files, isEmpty);
  });

  testWidgets('un gasto compartido: sin nombres se numeran las personas', (
    tester,
  ) async {
    await pumpApp(tester);
    await openShare(tester, 'Cena');
    await tester.tap(find.byKey(const Key('share-format-text')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('share-show-names')));
    await tester.pumpAndSettle();
    await send(tester);
    final text = sharer.summaries.single.text!;
    expect(text, contains('Personas: 3'));
    expect(text, contains(r'Total: $90.000'));
    expect(text, contains(r'• Yo: $30.000'));
    expect(text, contains(r'• Persona 1: $30.000'));
    expect(text, contains(r'• Persona 2: $30.000'));
    expect(text, isNot(contains('Ana')));
    expect(text, isNot(contains('Luis')));
    expectNoAccount(text);
  });

  testWidgets('desde el gasto compartido abierto también se comparte', (
    tester,
  ) async {
    await pumpApp(tester);
    await go(tester, Routes.transactions);
    await tester.tap(find.text('Cena'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('shared-share')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('share-card')), findsOneWidget);
    expect(find.text('A cada uno le toca'), findsOneWidget);
    await tester.tap(find.byKey(const Key('share-format-text')));
    await tester.pumpAndSettle();
    await send(tester);
    expect(sharer.summaries.single.text, contains(r'• Ana: $30.000'));
  });

  testWidgets('una deuda: persona, monto, abonos y saldo pendiente', (
    tester,
  ) async {
    await pumpApp(tester);
    await go(tester, Routes.person(ana));
    await tester.tap(find.byKey(Key('share-debt-$debtId')));
    await tester.pumpAndSettle();
    expect(find.text('Si no, se ve "la otra persona".'), findsOneWidget);
    await tester.tap(find.byKey(const Key('share-format-text')));
    await tester.pumpAndSettle();
    await send(tester);
    final text = sharer.summaries.single.text!;
    expect(text, contains('Persona: Ana'));
    expect(text, contains('Concepto: Arreglo del carro'));
    expect(text, contains(r'Monto original: $200.000'));
    expect(text, contains(r'• 23 nov 2026: $50.000'));
    expect(text, contains(r'Saldo pendiente: $150.000'));
    expectNoAccount(text);
  });

  Future<String> sendAsText(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('share-format-text')));
    await tester.pumpAndSettle();
    await send(tester);
    return sharer.summaries.last.text!;
  }

  testWidgets('una compra a cuotas desde su movimiento: cuántas van y '
      'cuántas faltan, sin la tarjeta', (tester) async {
    await pumpApp(tester);
    await openShare(tester, 'Televisor');
    expect(find.text('Compra a cuotas'), findsOneWidget);
    final text = await sendAsText(tester);
    expect(text, contains('Valor de la compra: \$1.200.000'));
    expect(text, contains('Cuotas pagadas: 0 de 12'));
    expect(text, contains('Cuotas que faltan: 12'));
    expect(text, contains('Próxima cuota: \$100.000 · 15 dic 2026'));
    expect(text, contains('Falta por pagar: \$1.200.000'));
    expectNoAccount(text);
  });

  testWidgets('una compra a cuotas desde la tarjeta', (tester) async {
    await pumpApp(tester);
    await go(tester, Routes.card(visa));
    // La compra a cuotas (arriba), no el movimiento de la tarjeta.
    final plan = find.descendant(
      of: find.byType(ExpansionTile),
      matching: find.text('Televisor'),
    );
    await tester.ensureVisible(plan);
    await tester.pumpAndSettle();
    await tester.tap(plan);
    await tester.pumpAndSettle();
    final share = find.byWidgetPredicate(
      (w) =>
          w is ListTile &&
          w.key is ValueKey<String> &&
          (w.key! as ValueKey<String>).value.startsWith('plan-share-'),
    );
    await tester.ensureVisible(share);
    await tester.pumpAndSettle();
    await tester.tap(share);
    await tester.pumpAndSettle();
    final text = await sendAsText(tester);
    expect(text, contains('Cuotas pagadas: 0 de 12'));
    expectNoAccount(text);
  });

  testWidgets('un préstamo del banco: cuántas cuotas van y cuántas faltan', (
    tester,
  ) async {
    await pumpApp(tester);
    await go(tester, Routes.loan(loanId));
    await tester.tap(find.byKey(const Key('loan-share')));
    await tester.pumpAndSettle();
    expect(find.text('Préstamo'), findsOneWidget);
    final text = await sendAsText(tester);
    expect(text, contains('Concepto: Libre inversión'));
    expect(text, contains('Monto prestado: \$1.000.000'));
    expect(text, contains('Valor de la cuota: \$342.022'));
    expect(text, contains('Cuotas pagadas: 0 de 3'));
    expect(text, contains('Cuotas que faltan: 3'));
    expect(text, contains('Próxima cuota: \$342.022 · 10 ene 2027'));
    expect(text, contains('Intereses que faltan: unos \$20.067 (estimado)'));
    expect(text, contains('Capital que falta: \$1.000.000'));
    expectNoAccount(text);
  });
}

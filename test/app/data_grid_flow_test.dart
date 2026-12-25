import 'dart:convert';

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/file_picker.dart';
import 'package:finanzas_app/data/io/table_file.dart';
import 'package:finanzas_app/data/io/xlsx.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/data_grid/presentation/import_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/achievements.dart';
import '../helpers/attachment_fakes.dart';
import '../helpers/emoji_finder.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
final today = LocalDate(2026, 11, 26);

class FakePicker implements FilePicker {
  PickedFile? next;

  @override
  Future<PickedFile?> pickSpreadsheet() async => next;
}

void main() {
  late AppDatabase db;
  late String bancolombia;
  late String nequi;
  late FakePicker picker;
  late FakeSharer sharer;

  setUp(() async {
    db = createTestDatabase();
    picker = FakePicker();
    sharer = FakeSharer();
    final accounts = DriftAccountRepository(db);
    bancolombia = await accounts.create(
      AccountInput(
        name: 'Bancolombia',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: cop(1000000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    nequi = await accounts.create(
      AccountInput(
        name: 'Nequi',
        kind: AccountKind.wallet,
        currencyCode: 'COP',
        openingBalance: cop(180000),
        openingDate: LocalDate(2026, 1, 1),
      ),
    );
    final cats = await DriftCategoryRepository(db).watchAll().first;
    String cat(String name) => cats.firstWhere((c) => c.name == name).id;
    final ledger = DriftLedgerRepository(db);
    await ledger.record(
      ExpenseDraft(
        date: today,
        amount: cop(50000),
        accountId: bancolombia,
        categoryId: cat('Alimentación'),
        description: 'Almuerzo',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: today.addDays(-1),
        amount: cop(45000),
        accountId: nequi,
        categoryId: cat('Entretenimiento'),
        description: 'Netflix',
      ),
    );
    await ledger.record(
      IncomeDraft(
        date: today.addDays(-2),
        amount: cop(200000),
        accountId: bancolombia,
        categoryId: cat('Trabajo'),
        description: 'Pago de Juan',
      ),
    );
  });
  tearDown(() => db.close());

  Future<void> pumpGrid(WidgetTester tester) async {
    // Pantalla ancha: la tabla completa cabe sin desplazarse.
    tester.view.physicalSize = const Size(2800, 2400);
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
          filePickerProvider.overrideWithValue(picker),
          fileSharerProvider.overrideWithValue(sharer),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    await tester.tap(find.text('Datos').last);
    await tester.pumpAndSettle();
  }

  Future<List<TransactionView>> allTxs(WidgetTester tester) async =>
      (await tester.runAsync(
        () => DriftLedgerRepository(db).watchTransactions().first,
      ))!;

  Future<TransactionView> txNamed(WidgetTester tester, String d) async =>
      (await allTxs(tester)).firstWhere((t) => t.description == d);

  Finder cell(String txId, String column) =>
      find.byKey(Key('grid-cell-$txId-$column'));

  /// Descripciones en el orden en que aparecen en la tabla.
  List<String> order(WidgetTester tester) {
    final texts = <String>[];
    for (final e
        in find
            .descendant(
              of: find.byKey(const Key('grid-rows')),
              matching: find.byType(Text),
            )
            .evaluate()) {
      final t = (e.widget as Text).data;
      if (t == 'Almuerzo' || t == 'Netflix' || t == 'Pago de Juan') {
        texts.add(t!);
      }
    }
    return texts;
  }

  testWidgets('columnas, orden por encabezado y celdas vacías', (tester) async {
    await pumpGrid(tester);
    for (final h in [
      'Fecha',
      'Tipo',
      'Categoría',
      'Descripción',
      'Cuenta',
      'Tarjeta',
      'Importe',
    ]) {
      expect(find.text(h), findsWidgets);
    }
    expect(find.text('26/11/2026'), findsOneWidget);
    expect(order(tester), ['Almuerzo', 'Netflix', 'Pago de Juan']);

    // Fecha: del más antiguo al más reciente.
    await tester.tap(find.byKey(const Key('grid-header-date')));
    await tester.pumpAndSettle();
    expect(order(tester), ['Pago de Juan', 'Netflix', 'Almuerzo']);

    // Importe: de mayor a menor.
    await tester.tap(find.byKey(const Key('grid-header-amount')));
    await tester.pumpAndSettle();
    expect(order(tester), ['Pago de Juan', 'Almuerzo', 'Netflix']);

    // Descripción: A → Z.
    await tester.tap(find.byKey(const Key('grid-header-description')));
    await tester.pumpAndSettle();
    expect(order(tester), ['Almuerzo', 'Netflix', 'Pago de Juan']);
  });

  testWidgets('una transferencia muestra en Categoría el mismo dibujo que en '
      'Movimientos', (tester) async {
    await tester.runAsync(
      () => DriftLedgerRepository(db).record(
        TransferDraft(
          date: today,
          amount: cop(30000),
          fromAccountId: bancolombia,
          toAccountId: nequi,
        ),
      ),
    );
    await pumpGrid(tester);
    final transfer = (await allTxs(tester))
        .firstWhere((t) => t.type == TransactionType.transfer);
    final category = cell(transfer.id, 'category');
    expect(
      find.descendant(of: category, matching: findEmojiText('Transferencia')),
      findsOneWidget,
    );
    final image = tester.widget<Image>(
      find.descendant(of: category, matching: find.byType(Image)),
    );
    expect(
      (image.image as AssetImage).assetName,
      'assets/emojis/light/transferencia.webp',
    );
    // Un gasto sigue con el emoji de su categoría.
    final lunch = await txNamed(tester, 'Almuerzo');
    expect(
      find.descendant(
        of: cell(lunch.id, 'category'),
        matching: findEmojiText('🍽️ Alimentación'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('editar celdas: descripción, cuenta y tipo; los saldos se '
      'recalculan', (tester) async {
    await pumpGrid(tester);
    var tx = await txNamed(tester, 'Almuerzo');

    await tester.tap(cell(tx.id, 'description'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('cell-text')),
      'Almuerzo ejecutivo',
    );
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    tx = await txNamed(tester, 'Almuerzo ejecutivo');

    // Cuenta: de Bancolombia a Nequi.
    await tester.tap(cell(tx.id, 'account'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('pay-$nequi-')));
    await tester.pumpAndSettle();
    expect(find.text('Pagado con Nequi'), findsOneWidget);
    tx = await txNamed(tester, 'Almuerzo ejecutivo');
    expect(tx.mainLine.accountId, nequi);

    // Tipo: el gasto era un ingreso (con categoría de ingreso).
    await tester.tap(cell(tx.id, 'type'));
    await tester.pumpAndSettle();
    await tester.tap(findEmojiText('💼 Trabajo').last);
    await tester.pumpAndSettle();
    expect(find.text('Ahora es ingreso'), findsOneWidget);
    tx = await txNamed(tester, 'Almuerzo ejecutivo');
    expect(tx.type, TransactionType.income);
    expect(tx.effect, cop(50000));

    // Nequi: 80.000 − 45.000 (Netflix) + 50.000 = 85.000.
    final balances = (await tester.runAsync(
      () => DriftAccountRepository(db).watchBalances().first,
    ))!;
    expect(
      balances.firstWhere((b) => b.account.id == nequi).balance,
      cop(185000),
    );
  });

  testWidgets('exportar a Excel solo lo filtrado', (tester) async {
    await pumpGrid(tester);
    await tester.enterText(find.byKey(const Key('grid-search')), 'netflix');
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('grid-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exportar a Excel'));
    await tester.pumpAndSettle();
    expect(find.text('Exportar 1 movimiento'), findsOneWidget);
    await tester.tap(find.text('Exportar').last);
    await tester.pumpAndSettle();

    final (name, bytes) = sharer.shared.single;
    expect(name, 'movimientos_2026-11-26.xlsx');
    final rows = Xlsx.decode(bytes);
    expect(rows, hasLength(2));
    expect(rows[1].sublist(0, 5), [
      '2026-11-25',
      'Gasto',
      'Entretenimiento',
      'Netflix',
      'Nequi',
    ]);
    expect(rows[1][8], '45000');
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.sheetReady), 1);
  });

  testWidgets('importar CSV: errores y duplicados no entran; deshacer '
      'devuelve todo', (tester) async {
    picker.next = PickedFile(
      'extracto.csv',
      utf8.encode(
        'Fecha;Concepto;Valor\n'
        '26/11/2026;Almuerzo;-50.000\n' // duplicado del que ya existe
        '24/11/2026;Mercado;-120.000\n'
        '23/11/2026;Reembolso;30.000\n'
        '31/02/2026;Fecha mala;-1.000\n',
      ),
    );
    await pumpGrid(tester);
    await tester.tap(find.byKey(const Key('grid-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importar archivo…'));
    await tester.pumpAndSettle();

    // Columnas reconocidas solas; falta elegir la cuenta.
    expect(find.text('Elige la cuenta de los movimientos.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('import-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bancolombia · Cuenta de ahorros').last);
    await tester.pumpAndSettle();

    expect(
      find.text('2 listas · 1 posibles duplicados · 1 con errores'),
      findsOneWidget,
    );
    await tester.scrollUntilVisible(
      find.textContaining('Fecha no válida'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(ImportPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.textContaining('Fecha no válida'), findsOneWidget);
    await tester.tap(find.byKey(const Key('import-confirm')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importar').last);
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);

    expect(find.text('Se importaron 2 movimientos.'), findsOneWidget);
    var txs = await allTxs(tester);
    expect(txs, hasLength(5));
    expect(txs.where((t) => t.description == 'Almuerzo'), hasLength(1));
    final market = txs.firstWhere((t) => t.description == 'Mercado');
    expect(market.categoryName, 'Otros gastos');
    expect(market.effect, cop(-120000));

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    txs = await allTxs(tester);
    expect(txs, hasLength(3));
  });

  testWidgets('un archivo ilegible muestra el motivo', (tester) async {
    picker.next = PickedFile('viejo.xls', utf8.encode('x'));
    await pumpGrid(tester);
    await tester.tap(find.byKey(const Key('grid-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Importar archivo…'));
    await tester.pumpAndSettle();
    expect(find.textContaining('.xls (Excel 97-2003)'), findsOneWidget);
  });
}

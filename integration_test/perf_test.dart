// Medición de rendimiento en un teléfono real (no es parte de `flutter test`).
//
// Usa datos de prueba en memoria y se instala como una app aparte
// (com.hoymoni.app.perf). Seguir los pasos de docs/DESARROLLO.md
// («Medir el rendimiento en el teléfono»): `flutter drive` sin el APK ya
// compilado desinstaló una vez la app real con sus datos.
//
// Resultados en build/perf/: un resumen de cuadros por escenario y tiempos.json.
import 'package:drift/drift.dart' show Value;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/data_grid/presentation/data_grid_page.dart';
import 'package:finanzas_app/features/reports/presentation/reports_page.dart';
import 'package:finanzas_app/features/transactions/presentation/transactions_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_capture.dart';
import '../test/helpers/fake_notifications.dart';
import '../test/helpers/fake_security.dart';
import '../test/helpers/test_database.dart';

/// 5 años de uso intenso, como la medición de la Fase 10.
const _movements = 9000;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  final times = <String, int>{};
  binding.reportData = {'tiempos': times};

  Widget app(AppDatabase db) => ProviderScope(
    overrides: [
      databaseProvider.overrideWithValue(db),
      ...securityOverrides(),
      notificationSchedulerProvider.overrideWithValue(
        FakeNotificationScheduler(),
      ),
      // Sin captura: no lee avisos reales ni muestra su novedad.
      captureBridgeProvider.overrideWithValue(
        FakeCaptureBridge(isSupported: false),
      ),
    ],
    child: const FinanzasApp(),
  );

  /// Milisegundos hasta que aparece [finder] (máximo 20 s).
  Future<int> until(WidgetTester tester, Finder finder) async {
    final watch = Stopwatch()..start();
    while (finder.evaluate().isEmpty) {
      if (watch.elapsed > const Duration(seconds: 20)) {
        fail('No apareció: $finder');
      }
      await tester.pump(const Duration(milliseconds: 8));
    }
    return watch.elapsedMilliseconds;
  }

  Finder inside(Type page, Finder finder) =>
      find.descendant(of: find.byType(page), matching: finder);

  /// Centro de la pantalla. Deslizar desde ahí sirve para todas las
  /// pestañas: en Datos la lista es más ancha que la pantalla y su centro queda
  /// fuera, así que un `fling` sobre la lista no la movía.
  Offset middle(WidgetTester tester) =>
      (tester.view.physicalSize / tester.view.devicePixelRatio).center(
        Offset.zero,
      );

  /// Desliza rápido hacia abajo y hacia arriba, como al buscar algo.
  Future<void> flingAround(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.flingFrom(middle(tester), const Offset(0, -900), 4000);
      await tester.pumpAndSettle();
    }
    for (var i = 0; i < 3; i++) {
      await tester.flingFrom(middle(tester), const Offset(0, 900), 4000);
      await tester.pumpAndSettle();
    }
  }

  testWidgets('recorrido inicial: 11 pasos', semanticsEnabled: false, (
    tester,
  ) async {
    // Diagnóstico: --dart-define=PERF_BUILDS=true marca en la línea de tiempo
    // cada widget que se reconstruye (más lento; solo para buscar la causa).
    debugProfileBuildsEnabled = const bool.fromEnvironment('PERF_BUILDS');
    addTearDown(() => debugProfileBuildsEnabled = false);
    final db = createTestDatabase();
    addTearDown(db.close);
    // Cada tramo por separado: la línea de tiempo guarda solo lo último.
    await binding.traceAction(() async {
      await tester.pumpWidget(app(db));
      times['recorrido_listo_ms'] = await until(
        tester,
        find.byKey(const Key('onboarding-next')),
      );
      await tester.pumpAndSettle();
    }, reportKey: 'paso_01');
    // El paso de la captura no tiene «Siguiente».
    final later = find.byKey(const Key('capture-intro-later'));
    for (var step = 2; step <= 11; step++) {
      await binding.traceAction(() async {
        await tester.tap(
          later.evaluate().isEmpty
              ? find.byKey(const Key('onboarding-next'))
              : later,
        );
        await tester.pumpAndSettle();
      }, reportKey: 'paso_${step.toString().padLeft(2, '0')}');
    }
    await binding.traceAction(() async {
      final watch = Stopwatch()..start();
      await tester.tap(find.byKey(const Key('onboarding-no-pin')));
      times['entrar_a_inicio_ms'] =
          watch.elapsedMilliseconds + await until(tester, find.text('Hola'));
      await tester.pumpAndSettle();
    }, reportKey: 'entrar_a_inicio');
  });

  testWidgets('la app con $_movements movimientos', semanticsEnabled: false, (
    tester,
  ) async {
    final db = createTestDatabase();
    addTearDown(db.close);
    times['registrar_${_movements}_ms'] = await _seed(db);

    await binding.traceAction(() async {
      await tester.pumpWidget(app(db));
      times['abrir_hasta_inicio_ms'] = await until(tester, find.text('Hola'));
      await tester.pumpAndSettle();
      await flingAround(tester);
    }, reportKey: 'inicio');

    await binding.traceAction(() async {
      await tester.tap(find.text('Movimientos'));
      times['pestana_movimientos_ms'] = await until(
        tester,
        inside(TransactionsPage, find.textContaining('Compra #')),
      );
      await tester.pumpAndSettle();
      await flingAround(tester);
    }, reportKey: 'movimientos');

    await binding.traceAction(() async {
      await tester.tap(find.text('Datos'));
      times['pestana_datos_ms'] = await until(
        tester,
        inside(DataGridPage, find.textContaining('Compra #')),
      );
      await tester.pumpAndSettle();
      await flingAround(tester);
    }, reportKey: 'datos');

    await binding.traceAction(() async {
      await tester.tap(find.text('Informes'));
      times['pestana_informes_ms'] = await until(
        tester,
        inside(ReportsPage, find.text('Ingresos y gastos')),
      );
      await tester.pumpAndSettle();
      await flingAround(tester);
    }, reportKey: 'informes');
  });
}

/// Registra [_movements] movimientos repartidos en 5 años (como una
/// importación: una sola transacción) y devuelve cuánto tardó.
Future<int> _seed(AppDatabase db) async {
  await db
      .update(db.userProfileTable)
      .write(const UserProfileTableCompanion(onboardingCompleted: Value(true)));
  final today = LocalDate.fromDateTime(DateTime.now());
  final start = today.addDays(-5 * 365);
  final accounts = DriftAccountRepository(db);
  final ids = [
    for (final (name, kind) in [
      ('Bancolombia', AccountKind.bank),
      ('Nequi', AccountKind.wallet),
      ('Billetera', AccountKind.cash),
    ])
      await accounts.create(
        AccountInput(
          name: name,
          kind: kind,
          currencyCode: 'COP',
          // Alcanza para todos los gastos: sin saldo no se gasta (D70).
          openingBalance: Money.major(900000000, 'COP'),
          openingDate: start,
        ),
      ),
  ];
  final categories = await DriftCategoryRepository(db).watchAll().first;
  final expenses = [
    for (final c in categories)
      if (c.kind == CategoryKind.expense && !c.isProtected) c.id,
  ];
  final incomes = [
    for (final c in categories)
      if (c.kind == CategoryKind.income) c.id,
  ];

  final drafts = <TransactionDraft>[
    for (var i = 0; i < _movements; i++)
      if (i % 15 == 0)
        IncomeDraft(
          date: start.addDays(i * 5 * 365 ~/ _movements),
          amount: Money.major(1500000 + (i % 7) * 10000, 'COP'),
          accountId: ids[0],
          categoryId: incomes[i % incomes.length],
          description: 'Ingreso #$i',
        )
      else
        ExpenseDraft(
          date: start.addDays(i * 5 * 365 ~/ _movements),
          amount: Money.major(4000 + (i * 37) % 180000, 'COP'),
          accountId: ids[i % ids.length],
          categoryId: expenses[i % expenses.length],
          description: 'Compra #$i',
        ),
  ];
  final watch = Stopwatch()..start();
  await DriftLedgerRepository(db).recordAll(drafts);
  return watch.elapsedMilliseconds;
}

import 'dart:io';
import 'dart:math' as math;

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/app/theme/app_typography.dart';
import 'package:finanzas_app/app/theme/look_palette.dart';
import 'package:finanzas_app/app/theme/report_chart_colors.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_budget_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:finanzas_app/features/home/presentation/home_page.dart';
import 'package:finanzas_app/shared/widgets/money_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int m, int day) => LocalDate(2026, m, day);

/// El rediseño (D62): ruleta de gastos, conteo del saldo, isla y paleta sin
/// crema.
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
    await ledger.record(
      IncomeDraft(
        date: d(11, 1),
        amount: cop(3000000),
        accountId: bank,
        categoryId: cats['Trabajo']!,
        description: 'Salario de noviembre',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: d(11, 3),
        amount: cop(200000),
        accountId: bank,
        categoryId: cats['Alimentación']!,
        description: 'Mercado del mes en el supermercado',
      ),
    );
    await ledger.record(
      ExpenseDraft(
        date: d(11, 5),
        amount: cop(600000),
        accountId: visa,
        categoryId: cats['Compras']!,
        installments: 3,
      ),
    );
    await DriftBudgetRepository(db).create(
      BudgetInput(categoryId: cats['Alimentación']!, limit: cop(500000)),
    );
    final profile = DriftProfileRepository(db);
    await profile.completeOnboarding(displayName: 'Ana');
    await profile.updateThemePreference(theme);
    await skipHomeIntro(db);
  }

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  Future<void> pumpApp(
    WidgetTester tester, {
    ThemePreference theme = ThemePreference.light,
    MemorySecureStore? store,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.runAsync(() => seed(theme));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(store: store),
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
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
  }

  int selectedTab(WidgetTester tester) =>
      tester.widget<FloatingNavBar>(find.byType(FloatingNavBar)).selectedIndex;

  Future<void> openWheel(WidgetTester tester) async {
    await pumpApp(tester);
    await settle(tester);
    await tester.drag(
      find
          .descendant(
            of: find.byType(HomePage),
            matching: find.byType(Scrollable),
          )
          .first,
      const Offset(0, -250),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home-donut')));
    await tester.pumpAndSettle();
  }

  // Noviembre: Compras $600.000 (75 %) y Alimentación $200.000 (25 %).
  String shown(WidgetTester tester) =>
      tester.widget<Text>(find.byKey(const Key('wheel-amount'))).data!;

  group('ruleta de gastos', () {
    testWidgets('tocar la dona la abre sin salir de Inicio', (tester) async {
      await openWheel(tester);
      expect(find.byKey(const Key('wheel')), findsOneWidget);
      expect(selectedTab(tester), 0);
      expect(shown(tester), r'$600.000');
      expect(find.text('75 % de tus gastos'), findsOneWidget);

      // Tocar el fondo la cierra y la dona vuelve.
      await tester.tapAt(const Offset(30, 700));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wheel')), findsNothing);
      expect(selectedTab(tester), 0);
      final donut = find.ancestor(
        of: find.byKey(const Key('home-donut')),
        matching: find.byType(Opacity),
      );
      expect(tester.widget<Opacity>(donut.first).opacity, 1);
    });

    testWidgets('tocar una porción la lleva al marcador', (tester) async {
      await openWheel(tester);
      final wheel = find.byKey(const Key('wheel'));
      final center = tester.getCenter(wheel);
      // Compras (75 %) está centrada arriba; abajo queda Alimentación.
      final radius = tester.getSize(wheel).width / 2 / 1.24 * 0.87;
      await tester.tapAt(center + Offset(0, radius));
      await tester.pumpAndSettle();
      expect(shown(tester), r'$200.000');
      expect(find.text('25 % de tus gastos'), findsOneWidget);
    });

    testWidgets('girarla con el dedo cambia de porción', (tester) async {
      await openWheel(tester);
      final wheel = find.byKey(const Key('wheel'));
      final center = tester.getCenter(wheel);
      final radius = tester.getSize(wheel).width / 2 / 1.24 * 0.87;
      // Media vuelta despacio: queda Alimentación bajo el marcador.
      final finger = await tester.startGesture(center + Offset(radius, 0));
      for (var i = 1; i <= 36; i++) {
        final a = math.pi * i / 36;
        await finger.moveTo(
          center + Offset(radius * math.cos(a), radius * math.sin(a)),
        );
        await tester.pump(const Duration(milliseconds: 40));
      }
      await tester.pump(const Duration(seconds: 1));
      await finger.up();
      await tester.pumpAndSettle();
      expect(shown(tester), r'$200.000');
    });

    testWidgets('el enlace lleva a Informes', (tester) async {
      await openWheel(tester);
      await tester.tap(find.byKey(const Key('wheel-report')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wheel')), findsNothing);
      expect(selectedTab(tester), 3);
    });

    testWidgets('se cierra con el botón de volver', (tester) async {
      await openWheel(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('wheel')), findsNothing);
      expect(selectedTab(tester), 0);
    });
  });

  group('conteo del saldo', () {
    Finder amounts() => find.byType(CountUpMoney);
    String first(WidgetTester tester) => tester
        .widget<Text>(
          find.descendant(of: amounts().first, matching: find.byType(Text)),
        )
        .data!;

    testWidgets('sube de 0 al valor exacto, una sola vez', (tester) async {
      await pumpApp(tester);
      final seen = <String>{};
      for (var i = 0; i < 300 && !seen.contains(r'$3.800.000'); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
        await tester.pump(const Duration(milliseconds: 16));
        if (amounts().hitTestable().evaluate().isNotEmpty) {
          seen.add(first(tester));
        }
      }
      expect(seen.length, greaterThan(10), reason: 'se ve subir');
      await settle(tester);
      expect(first(tester), r'$3.800.000');

      // Al volver a Inicio ya no cuenta otra vez.
      for (final tab in ['Ajustes', 'Inicio']) {
        await tester.tap(
          find.descendant(
            of: find.byType(FloatingNavBar),
            matching: find.text(tab),
          ),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(first(tester), r'$3.800.000');
      await settle(tester);
    });

    testWidgets('con "quitar animaciones" aparece directo', (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await pumpApp(tester);
      await settle(tester);
      expect(first(tester), r'$3.800.000');
    });

    testWidgets('solo en la tarjeta verde', (tester) async {
      await pumpApp(tester);
      await settle(tester);
      // Disponible y deuda de la tarjeta; ninguno en las demás pestañas.
      for (final tab in ['Movimientos', 'Datos', 'Informes', 'Ajustes']) {
        await tester.tap(
          find.descendant(
            of: find.byType(FloatingNavBar),
            matching: find.text(tab),
          ),
        );
        await tester.pumpAndSettle();
        expect(amounts(), findsNothing, reason: tab);
      }
    });
  });

  group('colores', () {
    test('en modo claro no queda crema ni beige', () {
      final s = AppTheme.light().colorScheme;
      for (final color in [
        s.surface,
        s.surfaceContainerLowest,
        s.surfaceContainerLow,
        s.surfaceContainer,
        s.surfaceContainerHigh,
        s.surfaceContainerHighest,
        s.secondaryContainer,
        s.outline,
        s.outlineVariant,
        s.onSurface,
        s.onSurfaceVariant,
      ]) {
        // Neutro: el rojo no supera al azul (en los beiges, sí).
        expect(color.r, lessThanOrEqualTo(color.b), reason: '$color');
      }
    });

    test('Informes: los textos sobre pastel se leen (4,5:1)', () {
      for (final c in [ReportChartColors.light, ReportChartColors.dark]) {
        for (final tone in [c.income, c.expense]) {
          expect(
            LookStyle.contrast(tone.onSoft, tone.soft),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
      // En oscuro, también las cifras. En claro son los tonos que pidió el
      // usuario (D80) y el verde no llega.
      const dark = ReportChartColors.dark;
      for (final tone in [dark.income, dark.expense]) {
        for (final background in [tone.soft, dark.card]) {
          expect(
            LookStyle.contrast(tone.text, background),
            greaterThanOrEqualTo(4.5),
          );
        }
      }
    });

    test('la letra es la misma en toda la app y va incluida', () {
      for (final theme in [AppTheme.light(), AppTheme.dark()]) {
        for (final style in [
          theme.textTheme.titleLarge,
          theme.textTheme.bodyMedium,
          theme.textTheme.labelLarge,
          theme.appBarTheme.titleTextStyle,
        ]) {
          expect(style?.fontFamily, AppTypography.family);
        }
      }
      final files = Directory('assets/fonts').listSync().map((f) => f.path);
      expect(files.where((f) => f.endsWith('.ttf')), hasLength(5));
    });
  });
}

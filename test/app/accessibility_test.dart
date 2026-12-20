import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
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
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/budgets/budget.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:finanzas_app/shared/widgets/glass_app_bar.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate d(int m, int day) => LocalDate(2026, m, day);

/// Zonas táctiles de 48, salvo lo que va a medio pasar detrás de la barra de
/// vidrio (D80): como en el borde de la pantalla, solo se cuenta lo que asoma.
class _TapTargets extends MinimumTapTargetGuideline {
  _TapTargets(WidgetTester tester)
    : _barBottom =
          tester
              .getBottomLeft(find.byType(GlassAppBar).hitTestable().first)
              .dy *
          tester.view.devicePixelRatio,
      super(
        size: const Size(48, 48),
        link: 'https://support.google.com/accessibility/android/answer/7101858',
      );

  final double _barBottom;

  @override
  bool shouldSkipNode(SemanticsNode node) {
    if (super.shouldSkipNode(node)) return true;
    var rect = node.rect;
    for (SemanticsNode? n = node; n != null; n = n.parent) {
      if (n.transform case final t?) rect = MatrixUtils.transformRect(t, rect);
    }
    return (rect.top - _barBottom).abs() < 1;
  }
}

/// Contraste del texto, salvo los porcentajes y las variaciones de Informes:
/// llevan el verde y el rojo que pidió el usuario (D80), y el verde claro no
/// llega a 4,5:1. El importe exacto está al lado, en tinta normal.
class _TextContrast extends MinimumTextContrastGuideline {
  const _TextContrast();

  static final _colored = RegExp(r'^(\d+ %|[+-]\$.+)$');

  @override
  bool shouldSkipNode(SemanticsData data) =>
      super.shouldSkipNode(data) || _colored.hasMatch(data.label);
}

/// Pautas de accesibilidad (Android y WCAG) en las pantallas principales, en
/// los dos temas, y textos sin cortar con la letra más grande.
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
  }

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  Future<void> pumpApp(
    WidgetTester tester, {
    ThemePreference theme = ThemePreference.light,
    double textScale = 1,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.runAsync(() => seed(theme));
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
    await settleBackgroundTasks(tester);
  }

  const tabs = ['Inicio', 'Movimientos', 'Datos', 'Informes', 'Ajustes'];

  Future<void> openTab(WidgetTester tester, String tab) async {
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text(tab),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Recorre la pantalla hacia abajo para que se construya todo su contenido.
  Future<void> scrollThrough(
    WidgetTester tester,
    Future<void> Function(int step) check,
  ) async {
    await check(0);
    final scrollables = find.byType(Scrollable).hitTestable();
    if (scrollables.evaluate().isEmpty) return;
    for (var step = 1; step <= 6; step++) {
      await tester.drag(scrollables.first, const Offset(0, -500));
      await tester.pumpAndSettle();
      await check(step);
    }
  }

  for (final theme in [ThemePreference.light, ThemePreference.dark]) {
    testWidgets('pautas de accesibilidad, tema ${theme.name}', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpApp(tester, theme: theme);
      final failures = <String>[];
      Future<void> check(String where, AccessibilityGuideline g) async {
        final result = await g.evaluate(tester);
        if (!result.passed) failures.add('$where — ${result.reason}');
      }

      for (final tab in tabs) {
        await openTab(tester, tab);
        await scrollThrough(tester, (step) async {
          await check('$tab/$step', _TapTargets(tester));
          await check('$tab/$step', labeledTapTargetGuideline);
          await check(
            '$tab/$step',
            tab == 'Informes' && theme == ThemePreference.light
                ? const _TextContrast()
                : textContrastGuideline,
          );
        });
      }
      handle.dispose();
      expect(failures, isEmpty, reason: failures.join('\n\n'));
    });
  }

  // Un fallo de diseño (texto desbordado, fila que no cabe) hace fallar la
  // prueba de esa pestaña.
  for (final scale in [1.3, 2.0]) {
    for (final tab in tabs) {
      testWidgets('con la letra a ${scale}x nada se corta: $tab', (
        tester,
      ) async {
        await pumpApp(tester, textScale: scale);
        await openTab(tester, tab);
        await scrollThrough(tester, (_) async {});
      });
    }
  }
}

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/router.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/app_shortcuts.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/transactions/presentation/transaction_editor.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/achievements.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Atajos del ícono y mosaico de los ajustes rápidos, sin el teléfono.
final class FakeAppShortcuts implements AppShortcuts {
  ShortcutAction? pending;
  TileOffer offer = TileOffer.added;
  int offers = 0;
  void Function()? _onArrived;

  /// Llega un acceso con la app abierta.
  void arrive(ShortcutAction action) {
    pending = action;
    _onArrived?.call();
  }

  @override
  Future<ShortcutAction?> take() async {
    final action = pending;
    pending = null;
    return action;
  }

  @override
  void listen(void Function() onArrived) => _onArrived = onArrived;

  @override
  void stopListening() => _onArrived = null;

  @override
  Future<TileOffer> offerTile() async {
    offers++;
    return offer;
  }
}

/// Accesos directos a "Agregar gasto" (D89).
void main() {
  late AppDatabase db;
  late FakeAppShortcuts shortcuts;

  setUp(() {
    db = createTestDatabase();
    shortcuts = FakeAppShortcuts();
  });
  tearDown(() => db.close());

  final editor = find.byType(TransactionEditor);

  TransactionType openType(WidgetTester tester) =>
      tester.widget<TransactionEditor>(editor).initialType;

  Future<void> pumpApp(WidgetTester tester, {MemorySecureStore? store}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(store: store),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          appShortcutsProvider.overrideWithValue(shortcuts),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
  }

  /// Ya terminó el recorrido antes de abrir la app.
  Future<void> onboarded(WidgetTester tester) => tester.runAsync(
    () => DriftProfileRepository(db).completeOnboarding(displayName: 'Ana'),
  );

  test('solo se aceptan "gasto" e "ingreso": el acceso no trae datos', () {
    expect(ShortcutAction.parse('expense'), ShortcutAction.expense);
    expect(ShortcutAction.parse('income'), ShortcutAction.income);
    for (final other in <Object?>[
      null,
      '',
      'transfer',
      'EXPENSE',
      {'type': 'expense', 'amount': 50000},
      ['expense'],
    ]) {
      expect(ShortcutAction.parse(other), isNull, reason: '$other');
    }
  });

  testWidgets('con la app cerrada, "Agregar ingreso" abre el registro de un '
      'ingreso', (tester) async {
    await onboarded(tester);
    shortcuts.pending = ShortcutAction.income;
    await pumpApp(tester);
    expect(editor, findsOneWidget);
    expect(openType(tester), TransactionType.income);
    expect(shortcuts.pending, isNull);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.oneTap), 1);
  });

  testWidgets('con la app abierta, "Agregar gasto" abre el registro, y uno '
      'repetido no abre otro encima', (tester) async {
    await pumpApp(tester);
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    expect(editor, findsNothing);

    shortcuts.arrive(ShortcutAction.expense);
    await settleBackgroundTasks(tester);
    expect(editor, findsOneWidget);
    expect(openType(tester), TransactionType.expense);

    shortcuts.arrive(ShortcutAction.income);
    await settleBackgroundTasks(tester);
    expect(editor, findsOneWidget);
    expect(openType(tester), TransactionType.expense);
    expect(shortcuts.pending, isNull, reason: 'se descarta, no queda en cola');
  });

  testWidgets('con PIN, el registro espera a que se desbloquee', (
    tester,
  ) async {
    final store = MemorySecureStore();
    await tester.runAsync(
      () => SecurityRepository(store, testPinHasher).setPin('2580'),
    );
    await onboarded(tester);
    shortcuts.pending = ShortcutAction.expense;
    await pumpApp(tester, store: store);
    expect(find.byKey(const Key('lock-screen')), findsOneWidget);
    expect(editor, findsNothing);
    expect(shortcuts.pending, ShortcutAction.expense);

    for (final digit in '2580'.split('')) {
      await tester.tap(find.byKey(Key('pin-key-$digit')));
      await tester.pump();
    }
    await settleBackgroundTasks(tester);
    expect(find.byKey(const Key('lock-screen')), findsNothing);
    expect(editor, findsOneWidget);
    expect(openType(tester), TransactionType.expense);
  });

  testWidgets('sin el recorrido inicial terminado, el acceso se descarta', (
    tester,
  ) async {
    shortcuts.pending = ShortcutAction.expense;
    await pumpApp(tester);
    expect(shortcuts.pending, isNull);
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    expect(editor, findsNothing);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.oneTap), 0);
  });

  group('Ajustes › Accesos directos', () {
    final row = find.byKey(const Key('settings-quick-tile'));

    Future<void> openRow(WidgetTester tester) async {
      await onboarded(tester);
      await pumpApp(tester);
      ProviderScope.containerOf(tester.element(find.byType(FinanzasApp)))
          .read(routerProvider)
          .go(Routes.settings);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await Scrollable.ensureVisible(tester.element(row), alignment: 0.4);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    testWidgets('ofrece agregar el mosaico', (tester) async {
      await openRow(tester);
      expect(shortcuts.offers, 1);
      expect(
        find.text('Listo: "Agregar gasto" ya está en tus ajustes rápidos.'),
        findsOneWidget,
      );
    });

    testWidgets('donde el teléfono no lo ofrece, explica cómo agregarlo', (
      tester,
    ) async {
      shortcuts.offer = TileOffer.unsupported;
      await openRow(tester);
      expect(find.text('Agrégalo a mano'), findsOneWidget);
    });
  });
}

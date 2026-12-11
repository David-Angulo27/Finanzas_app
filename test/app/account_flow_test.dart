import 'package:drift/drift.dart' show Value;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/account/auth_service.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/privacy/privacy_consent_repository.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_category_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/privacy/privacy_policy.dart';
import 'package:finanzas_app/features/privacy/presentation/privacy_policy_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_auth.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late MemorySecureStore store;
  late FakeAuthService auth;

  setUp(() {
    db = createTestDatabase();
    store = MemorySecureStore();
    auth = FakeAuthService();
  });
  tearDown(() => db.close());

  final welcome = find.byKey(const Key('welcome-google'));
  final tick = find.byKey(const Key('privacy-tick'));

  Future<void> tickPrivacy(WidgetTester tester) async {
    await tester.tap(tick);
    await tester.pumpAndSettle();
  }

  /// Abre la app; [mode] es cómo se eligió entrar antes (null: primera vez).
  Future<void> pumpApp(WidgetTester tester, {AccountMode? mode}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    if (mode != null) {
      store.values[AccountRepository.key] = mode.name;
      acceptPrivacy(store);
    }
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(store: store, accountMode: null, auth: auth),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('primera vez: Continuar con Google crea la cuenta, propone el '
      'nombre y entra', (tester) async {
    await pumpApp(tester);
    expect(find.text('¡Bienvenido a Hoymoni!'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding-next')));
    await tester.pumpAndSettle();
    expect(welcome, findsOneWidget);
    expect(find.text('Continuar sin cuenta'), findsOneWidget);
    // Sin elegir, no hay "Siguiente": la cuenta no se salta sin querer.
    expect(find.byKey(const Key('onboarding-next')), findsNothing);

    // La casilla empieza sin marcar; sin ella no se entra de ninguna forma.
    expect(tester.widget<CheckboxListTile>(tick).value, isFalse);
    for (final button in [
      welcome,
      find.byKey(const Key('welcome-local')),
      onboardingSkip,
    ]) {
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.textContaining('marca la casilla'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(welcome)).clearSnackBars();
      await tester.pumpAndSettle();
    }
    expect(auth.signIns, 0);
    expect(store.values, isEmpty);

    // Y se puede leer la política antes de aceptarla.
    await tester.tap(find.byKey(const Key('privacy-read')));
    await tester.pumpAndSettle();
    expect(find.byType(PrivacyPolicyPage), findsOneWidget);
    await tester.tap(find.byType(CloseButton));
    await tester.pumpAndSettle();

    await tickPrivacy(tester);
    await tester.tap(welcome);
    await tester.pumpAndSettle();
    expect(
      store.values[PrivacyConsentRepository.versionKey],
      PrivacyPolicy.version,
    );
    expect(
      DateTime.tryParse(store.values[PrivacyConsentRepository.dateKey]!),
      isNotNull,
    );
    expect(auth.signIns, 1);
    expect(store.values[AccountRepository.key], 'google');
    // Pasa sola al avatar; al volver, se ve la cuenta conectada.
    expect(find.text('Elige y modifica tu avatar'), findsOneWidget);
    await tester.tap(find.byKey(const Key('onboarding-back')));
    await tester.pumpAndSettle();
    expect(find.text('Conectado como Ana María Prueba.'), findsOneWidget);
    expect(welcome, findsNothing);

    await skipOnboarding(tester);
    // Con Google se toma su primer nombre (se cambia en Ajustes).
    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(find.text('Dinero disponible'), findsOneWidget);
  });

  testWidgets('continuar sin cuenta entra sin tocar Google', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('onboarding-next')));
    await tester.pumpAndSettle();
    await tickPrivacy(tester);
    await tester.tap(find.byKey(const Key('welcome-local')));
    await tester.pumpAndSettle();
    expect(auth.signIns, 0);
    expect(store.values[AccountRepository.key], 'local');
    expect(store.values[PrivacyConsentRepository.versionKey], isNotNull);
    expect(find.text('Elige y modifica tu avatar'), findsOneWidget);
  });

  testWidgets('errores al iniciar sesión: se explican y no cambia nada', (
    tester,
  ) async {
    await pumpApp(tester);
    await tester.tap(find.byKey(const Key('onboarding-next')));
    await tester.pumpAndSettle();

    await tickPrivacy(tester);
    auth.failWith = AuthErrorKind.network;
    await tester.tap(welcome);
    await tester.pumpAndSettle();
    expect(find.textContaining('No hay conexión'), findsOneWidget);
    expect(welcome, findsOneWidget);
    expect(store.values.containsKey(AccountRepository.key), isFalse);

    // Cerrar la ventana de Google no es un error.
    ScaffoldMessenger.of(tester.element(welcome)).clearSnackBars();
    await tester.pumpAndSettle();
    auth.failWith = AuthErrorKind.cancelled;
    await tester.tap(welcome);
    await tester.pumpAndSettle();
    expect(find.byType(SnackBar), findsNothing);
    expect(welcome, findsOneWidget);

    auth.failWith = AuthErrorKind.notConfigured;
    await tester.tap(welcome);
    await tester.pumpAndSettle();
    expect(find.textContaining('no está disponible'), findsOneWidget);
    expect(store.values.containsKey(AccountRepository.key), isFalse);
  });

  testWidgets('cerrar sesión vuelve a la bienvenida y no borra los datos; '
      'al volver a entrar todo sigue ahí', (tester) async {
    auth.session = testGoogleUser;
    await pumpApp(tester, mode: AccountMode.google);
    expect(welcome, findsNothing);
    await skipOnboarding(tester);
    await tester.runAsync(() async {
      final account = (await DriftAccountRepository(
        db,
      ).watchBalances().first).first.account.id;
      final work = (await DriftCategoryRepository(
        db,
      ).watchAll().first).firstWhere((c) => c.kind == CategoryKind.income).id;
      await DriftLedgerRepository(db).record(
        IncomeDraft(
          date: LocalDate(2026, 12, 1),
          amount: Money.major(100000, 'COP'),
          accountId: account,
          categoryId: work,
          description: 'Salario',
        ),
      );
    });
    await settleBackgroundTasks(tester);

    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ana María Prueba'), findsOneWidget);
    await tester.tap(find.byKey(const Key('account-sign-out')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tus datos se quedan'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Cerrar sesión'));
    await tester.pumpAndSettle();

    expect(auth.signOuts, 1);
    expect(welcome, findsOneWidget);
    expect(store.values.containsKey(AccountRepository.key), isFalse);
    final rows = await tester.runAsync(
      () => db.select(db.transactionTable).get(),
    );
    expect(rows, hasLength(1));

    // Entra de nuevo: directo al inicio (ya configurado), con sus datos. Puede
    // ser otra persona: vuelve a autorizar.
    expect(store.values[PrivacyConsentRepository.versionKey], isNull);
    expect(tester.widget<CheckboxListTile>(tick).value, isFalse);
    await tickPrivacy(tester);
    await tester.tap(welcome);
    await tester.pumpAndSettle();
    expect(find.text('Dinero disponible'), findsOneWidget);
    await showOnHome(tester, find.text('Salario'));
    expect(find.text('Salario'), findsWidgets);
  });

  testWidgets('si Google revocó la sesión, al abrir pide entrar de nuevo', (
    tester,
  ) async {
    // Ya pasó el recorrido inicial: solo se pide la cuenta.
    await tester.runAsync(
      () => db
          .update(db.userProfileTable)
          .write(
            const UserProfileTableCompanion(onboardingCompleted: Value(true)),
          ),
    );
    await pumpApp(tester, mode: AccountMode.google);
    expect(welcome, findsOneWidget);
    expect(onboardingSkip, findsNothing);

    // Y si la revoca con la app abierta, también.
    auth.session = testGoogleUser;
    await tester.tap(welcome);
    await tester.pumpAndSettle();
    expect(welcome, findsNothing);
    auth.revoke();
    await tester.pumpAndSettle();
    expect(welcome, findsOneWidget);
  });

  testWidgets('sin conexión y con la sesión guardada, entra normal', (
    tester,
  ) async {
    auth
      ..session = testGoogleUser
      ..failWith = AuthErrorKind.network;
    await pumpApp(tester, mode: AccountMode.google);
    expect(welcome, findsNothing);
    expect(find.text('¡Bienvenido a Hoymoni!'), findsOneWidget);
    expect(auth.signIns, 0);
  });

  testWidgets('sin cuenta, se puede iniciar sesión después desde Ajustes', (
    tester,
  ) async {
    await pumpApp(tester, mode: AccountMode.local);
    await skipOnboarding(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('account-sign-in')));
    await tester.pumpAndSettle();
    expect(auth.signIns, 1);
    expect(store.values[AccountRepository.key], 'google');
    expect(find.byKey(const Key('account-google')), findsOneWidget);
  });
}

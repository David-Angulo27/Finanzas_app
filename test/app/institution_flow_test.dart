import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/app_info.dart';
import 'package:finanzas_app/data/io/external_links.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/institutions/institution.dart';
import 'package:finanzas_app/shared/widgets/credit_card_face.dart';
import 'package:finanzas_app/shared/widgets/emoji_view.dart';
import 'package:finanzas_app/shared/widgets/entity_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Entidad, color y franquicia de cuentas y tarjetas (D63).
void main() {
  late _FakeLinks links;
  setUp(() => links = _FakeLinks());
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  const zero = Money.zero('COP');
  final day = LocalDate(2026, 11, 1);

  Future<void> pumpApp(
    WidgetTester tester, {
    Future<void> Function()? seed,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await DriftProfileRepository(db).completeOnboarding(displayName: 'Ana');
      await seed?.call();
    });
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
          appInfoProvider.overrideWithValue(const _FakeAppInfo('1.0.0')),
          externalLinksProvider.overrideWithValue(links),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    // Sin el cursor en un campo: si no, el formulario (ya más largo que la
    // pantalla) vuelve a desplazarse hasta él al cambiar algo.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openAccounts(WidgetTester tester) async {
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.text('Cuentas').hitTestable());
  }

  Future<void> newAccount(WidgetTester tester) async {
    await pumpApp(tester);
    await openAccounts(tester);
    await tap(tester, find.text('Nueva cuenta'));
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  Future<Account> saved(WidgetTester tester, String name) async =>
      (await tester.runAsync(
        () => DriftAccountRepository(db).watchBalances().first,
      ))!.map((b) => b.account).singleWhere((a) => a.name == name);

  testWidgets('escribir el nombre reconoce la entidad y se guarda', (
    tester,
  ) async {
    await newAccount(tester);
    await tester.enterText(find.byType(TextField).first, 'Mi Nequi');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.textContaining('Detectamos'), findsNothing);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Detectamos: Nequi · Cambiar'), findsOneWidget);
    expect(find.text('NQ'), findsOneWidget);

    await tap(tester, find.text('Crear cuenta'));
    final account = await saved(tester, 'Mi Nequi');
    expect(account.look.institutionId, 'nequi');
    expect(account.look.institutionManual, isFalse);
    expect((account.color, account.institution), (LookColor.violeta, 'Nequi'));
    await settleBackgroundTasks(tester);
  });

  testWidgets('guardar sin esperar también la reconoce', (tester) async {
    await newAccount(tester);
    await tester.enterText(find.byType(TextField).first, 'Lulo');
    await tap(tester, find.text('Crear cuenta'));
    expect((await saved(tester, 'Lulo')).look.institutionId, 'lulo');
    await settleBackgroundTasks(tester);
  });

  testWidgets('un error de escritura pregunta antes de aplicar', (
    tester,
  ) async {
    await newAccount(tester);
    await type(tester, 'Bancolonbia');
    expect(find.text('¿Es Bancolombia?'), findsOneWidget);
    expect(find.text('BC'), findsNothing);
    await tap(tester, find.text('No'));
    expect(find.text('¿Es Bancolombia?'), findsNothing);
    expect(find.text('Elegir entidad'), findsOneWidget);

    await type(tester, 'bancolonvia');
    expect(find.text('¿Es Bancolombia?'), findsNothing, reason: 'ya dijo no');

    await type(tester, 'Davibienda');
    await tap(tester, find.text('Sí'));
    expect(find.text('Entidad: Davivienda · Cambiar'), findsOneWidget);
    expect(find.text('DV'), findsOneWidget);
  });

  testWidgets('lo elegido a mano no se sobrescribe al cambiar el nombre', (
    tester,
  ) async {
    await newAccount(tester);
    await type(tester, 'Viajes');
    await tap(tester, find.text('Elegir entidad'));
    await tester.enterText(find.byKey(const Key('institution-search')), 'wis');
    await tester.pumpAndSettle();
    expect(find.text('Nequi'), findsNothing);
    await tap(tester, find.text('Wise'));
    expect(find.text('Entidad: Wise · Cambiar'), findsOneWidget);
    await tap(tester, find.byKey(const Key('look-color-sol')));

    await tester.ensureVisible(find.byType(TextField).first);
    await type(tester, 'Nequi');
    expect(find.text('Entidad: Wise · Cambiar'), findsOneWidget);
    await tap(tester, find.text('Crear cuenta'));
    final account = await saved(tester, 'Nequi');
    expect(account.look.institutionId, 'wise');
    expect(account.color, LookColor.sol);
    expect(account.look.institutionManual, isTrue);
    expect(account.look.colorManual, isTrue);

    // Reabrirla y cambiarle el nombre tampoco la toca.
    await settleBackgroundTasks(tester);
    // La cuenta abre su pantalla (D90); el editor está en su barra.
    await tap(tester, find.text('Nequi'));
    await tap(tester, find.byKey(const Key('account-edit')));
    await type(tester, 'Bancolombia');
    expect(find.text('Entidad: Wise · Cambiar'), findsOneWidget);
  });

  testWidgets(
    'el selector propone los bancos del país y deja cambiarlo (D96)',
    (tester) async {
      Finder chipSays(String country) => find.descendant(
        of: find.byKey(const Key('institution-country')),
        matching: find.text(country),
      );
      await newAccount(tester);
      await type(tester, 'Viajes');
      await tap(tester, find.text('Elegir entidad'));
      // Colombia, por la moneda principal: aparecen sus entidades pequeñas.
      expect(chipSays('Colombia'), findsOneWidget);
      await tester.enterText(
        find.byKey(const Key('institution-search')),
        'fondo nacional',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('institution-fna')), findsOneWidget);

      // Otro país: sus bancos más conocidos.
      await tester.enterText(find.byKey(const Key('institution-search')), '');
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('institution-country')));
      await tap(tester, find.byKey(const Key('institution-country-MX')));
      expect(chipSays('México'), findsOneWidget);
      expect(find.byKey(const Key('institution-mx_bbva')), findsOneWidget);
      expect(find.byKey(const Key('institution-nequi')), findsNothing);
      // "Otra entidad" sigue ahí para las que no están.
      final search = find.byKey(const Key('institution-search'));
      await tester.enterText(search, 'Cooperativa Andes');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('institution-other')), findsOneWidget);
      await tester.enterText(search, 'bbva');
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('institution-mx_bbva')));
      await tap(tester, find.text('Crear cuenta'));
      expect((await saved(tester, 'Viajes')).look.institutionId, 'mx_bbva');
      await settleBackgroundTasks(tester);
    },
  );

  testWidgets('la llave Bre-B se valida, se guarda y se ve a medias (D96)', (
    tester,
  ) async {
    await newAccount(tester);
    await type(tester, 'Nequi');
    await tap(tester, find.text('Llave Bre-B (opcional)'));
    final key = find.byKey(const Key('account-key'));
    await tester.ensureVisible(key);
    await tester.enterText(key, '6011234567');
    await tap(tester, find.text('Crear cuenta'));
    expect(
      find.text('El celular debe tener 10 dígitos y empezar por 3.'),
      findsOneWidget,
    );

    await tester.ensureVisible(key);
    await tester.enterText(key, '+57 300 123 4567');
    await tap(tester, find.text('Crear cuenta'));
    final account = await saved(tester, 'Nequi');
    expect(account.paymentKey?.value, '3001234567');
    await settleBackgroundTasks(tester);

    // En su pantalla, a medias hasta que se pide verla.
    await tap(tester, find.text('Nequi'));
    final shown = find.byKey(const Key('account-payment-key-value'));
    await tester.ensureVisible(shown);
    expect(tester.widget<Text>(shown).data, '•••• 4567');
    await tap(tester, find.byKey(const Key('account-payment-key-show')));
    expect(tester.widget<Text>(shown).data, '3001234567');
  });

  testWidgets('la llave Bre-B no se ofrece en efectivo ni en otra moneda', (
    tester,
  ) async {
    await newAccount(tester);
    final section = find.byKey(const Key('account-key-section'));
    expect(section, findsOneWidget);
    await tap(tester, find.byType(DropdownButtonFormField<AccountKind>));
    await tap(tester, find.text('Efectivo').last);
    expect(section, findsNothing);
  });

  testWidgets('"Otra entidad" pide su nombre y conserva el que ya había', (
    tester,
  ) async {
    await pumpApp(
      tester,
      seed: () => DriftAccountRepository(db).create(
        AccountInput(
          name: 'Nómina',
          kind: AccountKind.savings,
          currencyCode: 'COP',
          openingBalance: zero,
          openingDate: day,
          institution: 'Cooperativa Andes',
        ),
      ),
    );
    await openAccounts(tester);
    expect(find.text('CA'), findsOneWidget);
    await tap(tester, find.text('Nómina'));
    await tap(tester, find.byKey(const Key('account-edit')));
    expect(find.text('Otra entidad · Cambiar'), findsOneWidget);
    expect(find.text('Cooperativa Andes'), findsOneWidget);
    await tap(tester, find.text('Guardar cambios'));
    final account = await saved(tester, 'Nómina');
    expect(account.institution, 'Cooperativa Andes');
    expect(account.look.institutionId, isNull);
    await settleBackgroundTasks(tester);
  });

  testWidgets('la tarjeta muestra la franquicia solo como texto en Inicio', (
    tester,
  ) async {
    await pumpApp(
      tester,
      seed: () => DriftCardRepository(db, DriftLedgerRepository(db)).create(
        CardInput(
          name: 'Tarjeta Nu Mastercard',
          currencyCode: 'COP',
          creditLimit: Money.major(1000000, 'COP'),
          currentDebt: Money.major(250000, 'COP'),
          openingDate: day,
          statementDay: 30,
          dueDay: 15,
        ),
      ),
    );
    await showOnHome(tester, find.byType(CreditCardFace));
    final face = find.byType(CreditCardFace);
    for (final text in ['Tarjeta Nu Mastercard', 'Crédito', r'$250.000']) {
      expect(
        find.descendant(of: face, matching: find.text(text)),
        findsOneWidget,
        reason: text,
      );
    }
    expect(
      find.descendant(of: face, matching: find.text('Mastercard')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: face, matching: find.textContaining('Pagar')),
      findsOneWidget,
    );
    // Nu: dibujo genérico, porque "NU" sería su propio logo.
    final avatar = find.descendant(
      of: face,
      matching: find.byType(EntityAvatar),
    );
    expect(
      find.descendant(of: avatar, matching: find.byType(EmojiIcon)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: avatar, matching: find.byType(Text)),
      findsNothing,
    );
  });

  testWidgets('Ajustes muestra el aviso legal', (tester) async {
    await pumpApp(tester);
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const Key('legal-notice')),
      300,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    expect(find.text('Acerca de'), findsOneWidget);
    expect(find.textContaining('no está afiliada'), findsOneWidget);

    // Sugerencias (D92): abre el formulario; sin navegador, lo dice.
    await tester.tap(find.byKey(const Key('settings-suggestions')));
    await tester.pumpAndSettle();
    expect(links.suggestionsOpened, 1);
    expect(find.textContaining('No hay un navegador'), findsNothing);
    links.canOpen = false;
    await tester.tap(find.byKey(const Key('settings-suggestions')));
    await tester.pumpAndSettle();
    expect(find.textContaining('No hay un navegador'), findsOneWidget);

    // Al final, solo la versión.
    await tester.scrollUntilVisible(
      find.byKey(const Key('app-version')),
      300,
      scrollable: find.byType(Scrollable).hitTestable().first,
    );
    expect(
      tester.widget<Text>(find.byKey(const Key('app-version'))).data,
      'Versión 1.0.0',
    );
  });
}

final class _FakeLinks implements ExternalLinks {
  bool canOpen = true;
  int suggestionsOpened = 0;

  @override
  Future<bool> mail(String address, {required String subject}) async => false;

  @override
  Future<bool> sheet(Uri url) async => false;

  @override
  Future<bool> suggestions() async {
    if (canOpen) suggestionsOpened++;
    return canOpen;
  }
}

final class _FakeAppInfo implements AppInfo {
  const _FakeAppInfo(this.value);

  final String? value;

  @override
  Future<String?> version() async => value;
}

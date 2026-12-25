import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/shared_text.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_card_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/achievements.dart';
import '../helpers/emoji_finder.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Un mensaje que llegó con "Compartir".
class _SharedText implements SharedTextInbox {
  _SharedText(this._text);

  String? _text;

  @override
  Future<String?> take() async {
    final text = _text;
    _text = null;
    return text;
  }
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = createTestDatabase();
    await DriftAccountRepository(db).create(
      AccountInput(
        name: 'Ahorros',
        kind: AccountKind.savings,
        currencyCode: 'COP',
        openingBalance: Money.major(1000000, 'COP'),
        openingDate: LocalDate(2026, 1, 1),
        lastDigits: '5678',
      ),
    );
  });
  tearDown(() => db.close());

  Future<int> count(String table, [String where = '1']) async =>
      (await db
              .customSelect('SELECT COUNT(*) AS n FROM $table WHERE $where')
              .getSingle())
          .read<int>('n');

  Future<void> pumpHome(
    WidgetTester tester, {
    double textScale = 1,
    String? shared,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.5;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
          sharedTextProvider.overrideWithValue(_SharedText(shared)),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 12, 9, 20, 16)),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
  }

  Future<void> openInbox(WidgetTester tester) async {
    await showOnHome(tester, find.byKey(const Key('capture-inbox')));
    await tester.tap(find.byKey(const Key('capture-inbox')));
    await tester.pumpAndSettle();
  }

  Future<void> paste(WidgetTester tester, String text) async {
    await tester.tap(find.text('Pegar mensaje'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('capture-text')), text);
    await tester.tap(find.text('Leer mensaje'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
  }

  const rappi =
      r'Banco: Compraste $45.900 en RAPPI con tu T.Deb *5678 el 09/12/2026 '
      '20:15.';
  const netflix =
      r'Banco: Compraste $30.000 en NETFLIX con tu T.Deb *5678 el 09/12/2026 '
      '19:00.';

  testWidgets('un mensaje pegado espera en la bandeja y solo al confirmarlo '
      'se registra', (tester) async {
    await pumpHome(tester);
    await showOnHome(tester, find.byKey(const Key('capture-inbox')));
    expect(find.text('Nuevo'), findsOneWidget);
    await openInbox(tester);
    await paste(tester, rappi);

    expect(find.text('RAPPI'), findsOneWidget);
    expect(find.text('Manual'), findsOneWidget);
    expect(find.text('Confianza alta'), findsOneWidget);
    expect(find.text('Ahorros'), findsOneWidget);
    expect(findEmojiText('🍽️ Alimentación'), findsOneWidget);
    expect(await count('transactions'), 0);

    // En Inicio: el contador, y ya no "Nuevo".
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await showOnHome(tester, find.byKey(const Key('capture-inbox')));
    expect(find.text('Nuevo'), findsNothing);
    expect(find.text('RAPPI'), findsOneWidget);
    await openInbox(tester);

    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(find.text(r'Gasto registrado: $45.900'), findsOneWidget);
    expect(find.text('Nada por revisar'), findsOneWidget);
    expect(await count('transactions'), 1);
    expect(
      await count(
        'detected_transactions',
        "status = 'confirmed' AND transaction_id IS NOT NULL",
      ),
      1,
    );
    await settleBackgroundTasks(tester);
    // Logro de Descubre Hoymoni (D111).
    expect(await earnedCount(tester, db, Achievement.captured), 1);
  });

  testWidgets('la bandeja explica cómo llegan los movimientos', (tester) async {
    await pumpHome(tester);
    await openInbox(tester);
    // Vacía: abierto. Se cierra y se vuelve a abrir.
    expect(find.textContaining('Manual: '), findsOneWidget);
    // Aquí no hay avisos que leer, como en un iPhone.
    expect(find.textContaining('Automática'), findsNothing);
    expect(find.textContaining('nada se registra sin que'), findsOneWidget);
    await tester.tap(find.byKey(const Key('capture-how')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Manual: '), findsNothing);
    await tester.tap(find.byKey(const Key('capture-how')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Manual: '), findsOneWidget);
    await settleBackgroundTasks(tester);
  });

  testWidgets('con movimientos por revisar, la explicación empieza cerrada', (
    tester,
  ) async {
    await pumpHome(tester);
    await openInbox(tester);
    await paste(tester, rappi);
    expect(find.text('¿Cómo llegan aquí?'), findsOneWidget);
    expect(find.textContaining('Manual: '), findsNothing);
    expect(find.text('RAPPI'), findsOneWidget);
  });

  testWidgets('tocar el avatar del inicio lleva al comienzo de Ajustes', (
    tester,
  ) async {
    await pumpHome(tester);
    // Aunque se haya quedado en otra pantalla de Ajustes.
    await tester.tap(find.text('Ajustes'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Categorías'));
    await tester.pumpAndSettle();
    expect(find.text('Toca para editar tu perfil'), findsNothing);
    await tester.tap(find.text('Inicio'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('home-avatar')));
    await tester.pumpAndSettle();
    expect(find.text('Toca para editar tu perfil'), findsOneWidget);
    await settleBackgroundTasks(tester);
  });

  testWidgets('códigos y mensajes sin dinero se explican y no se guardan', (
    tester,
  ) async {
    await pumpHome(tester);
    await openInbox(tester);
    await paste(tester, 'Tu código de verificación es 483920');
    expect(find.textContaining('Parece un código'), findsOneWidget);
    await tester.enterText(
      find.byKey(const Key('capture-text')),
      'Hola, ¿cómo vas?',
    );
    await tester.tap(find.text('Leer mensaje'));
    await settleBackgroundTasks(tester);
    expect(find.textContaining('No encontramos un movimiento'), findsOneWidget);
    expect(await count('detected_transactions'), 0);
  });

  testWidgets('pega lo que está copiado', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async =>
          call.method == 'Clipboard.getData' ? {'text': rappi} : null,
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpHome(tester);
    await openInbox(tester);
    await tester.tap(find.text('Pegar mensaje'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pegar lo copiado'));
    await tester.pumpAndSettle();
    expect(find.text(rappi), findsOneWidget);
  });

  testWidgets('editar antes de confirmar y recordar el comercio', (
    tester,
  ) async {
    await pumpHome(tester);
    await openInbox(tester);
    await paste(
      tester,
      r'Banco: Compraste $80.000 en FERRETERIA SOL con tu T.Deb *5678',
    );
    expect(find.text('Sin categoría'), findsOneWidget);

    // Le falta la categoría: se completa en el registro de siempre.
    await tester.tap(find.text('Completar'));
    await tester.pumpAndSettle();
    expect(find.text('80.000'), findsOneWidget);
    expect(find.text('FERRETERIA SOL'), findsWidgets);
    expect(find.byKey(const Key('split-button')), findsNothing);
    await tester.tap(findEmojiText('🏠 Vivienda'));
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();

    expect(find.text('¿Recordar esto para FERRETERIA SOL?'), findsOneWidget);
    await tester.tap(find.text('Recordar'));
    await tester.pumpAndSettle();
    expect(await count('transactions'), 1);
    expect(await count('merchant_rules', "merchant_key = 'ferreteria sol'"), 1);

    // El aviso de "registrado" tapa el botón unos segundos.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();

    // La próxima vez ya sabe la categoría.
    await paste(
      tester,
      r'Banco: Compraste $12.000 en FERRETERIA SOL con tu T.Deb *5678',
    );
    expect(findEmojiText('🏠 Vivienda'), findsOneWidget);
    expect(find.text('Confirmar'), findsOneWidget);
    await settleBackgroundTasks(tester);
  });

  testWidgets('confirmar varios muestra el resumen antes de registrar', (
    tester,
  ) async {
    await pumpHome(tester);
    await openInbox(tester);
    await paste(tester, rappi);
    await paste(tester, netflix);
    // Este no está completo: no entra en el grupo.
    await paste(tester, r'Banco: pago por $9.000 cuenta *0000');

    await tester.tap(find.text('Confirmar los 2 más seguros'));
    await tester.pumpAndSettle();
    expect(find.text('¿Registrar 2 movimientos?'), findsOneWidget);
    expect(find.text(r'RAPPI · $45.900'), findsOneWidget);
    expect(find.text('Gasto · Ahorros · Entretenimiento'), findsOneWidget);
    expect(await count('transactions'), 0);

    await tester.tap(find.text('Registrar').last);
    await tester.pumpAndSettle();
    expect(await count('transactions'), 2);
    expect(await count('detected_transactions', "status = 'pending'"), 1);
    await settleBackgroundTasks(tester);
  });

  testWidgets('descartar, restaurar y borrar lo no confirmado', (tester) async {
    await pumpHome(tester);
    await openInbox(tester);
    await paste(tester, rappi);
    await tester.tap(find.byTooltip('Descartar'));
    await tester.pumpAndSettle();
    expect(find.text('Nada por revisar'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ver descartados'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restaurar'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(200, 60));
    await tester.pumpAndSettle();
    expect(find.text('Confirmar'), findsOneWidget);

    await tester.tap(find.byType(PopupMenuButton<VoidCallback>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar lo no confirmado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar'));
    await tester.pumpAndSettle();
    expect(await count('detected_transactions'), 0);
    expect(await count('transactions'), 0);
  });

  testWidgets('con los 4 dígitos de una tarjeta de crédito, se reconoce sola', (
    tester,
  ) async {
    await DriftCardRepository(db, DriftLedgerRepository(db)).create(
      CardInput(
        name: 'Visa',
        currencyCode: 'COP',
        creditLimit: Money.major(3000000, 'COP'),
        currentDebt: const Money.zero('COP'),
        openingDate: LocalDate(2026, 1, 1),
        statementDay: 30,
        dueDay: 15,
      ),
    );
    await pumpHome(tester);
    await openInbox(tester);
    await paste(
      tester,
      r'Banco: Compraste $45.900 en RAPPI con tu T.Cred *1234 el 09/12/2026 '
      '20:15.',
    );
    expect(find.text('Cuenta sin asignar · termina en 1234'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // Se le ponen los dígitos a la tarjeta que ya existía.
    await showOnHome(tester, find.text('Visa'));
    await tester.tap(find.text('Visa'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Editar tarjeta'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('card-digits')), '1234');
    await tester.tap(find.text('Guardar cambios'));
    await tester.pumpAndSettle();
    expect(find.text('Visa ••1234'), findsOneWidget);

    // El pendiente ya sabe de qué tarjeta es.
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
    await tester.pumpAndSettle();
    await openInbox(tester);
    expect(find.text('Visa'), findsOneWidget);
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();
    expect(await count('transactions'), 1);
    await settleBackgroundTasks(tester);
  });

  testWidgets('lo que se comparte desde otra app se abre listo para leer', (
    tester,
  ) async {
    await pumpHome(tester, shared: rappi);
    expect(find.text('Movimientos detectados'), findsOneWidget);
    expect(find.text(rappi), findsOneWidget);
    expect(await count('detected_transactions'), 0);
    await tester.tap(find.text('Leer mensaje'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pumpAndSettle();
    expect(find.text('RAPPI'), findsOneWidget);
    expect(await count('transactions'), 0);
  });

  testWidgets('con letra muy grande nada se corta', (tester) async {
    await pumpHome(tester, textScale: 2);
    await openInbox(tester);
    await paste(tester, rappi);
    await paste(tester, netflix);
    expect(tester.takeException(), null);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(tester.takeException(), null);
  });
}

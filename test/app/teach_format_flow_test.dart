import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/template_download.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_capture_settings_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/device_ai.dart';
import 'package:finanzas_app/domain/capture/parser_template.dart';
import 'package:finanzas_app/features/capture/presentation/capture_words_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/home_scroll.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

final now = DateTime(2026, 12, 9, 20, 16);

class _FakeAi implements DeviceAi {
  DeviceAiStatus now = DeviceAiStatus.unavailable;
  String? Function(String prompt) answer = (_) => null;
  final asked = <String>[];

  @override
  Future<DeviceAiStatus> status() async => now;

  @override
  Future<void> download() async => now = DeviceAiStatus.downloading;

  @override
  Future<String?> ask(String prompt) async {
    asked.add(prompt);
    return answer(prompt);
  }
}

class _FakeDownload implements TemplateDownload {
  /// `null`: sin red.
  String? file;
  int times = 0;

  @override
  Future<String> fetch() async {
    times++;
    return file ?? (throw Exception('sin red'));
  }
}

void main() {
  late AppDatabase db;
  late FakeCaptureBridge bridge;
  late _FakeAi ai;
  late _FakeDownload download;

  setUp(() async {
    db = createTestDatabase();
    bridge = FakeCaptureBridge(allowed: true);
    ai = _FakeAi();
    download = _FakeDownload();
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
          captureBridgeProvider.overrideWithValue(bridge),
          deviceAiProvider.overrideWithValue(ai),
          templateDownloadProvider.overrideWithValue(download),
          clockProvider.overrideWithValue(FixedClock(now)),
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
    // El aviso de antes tapa el botón unos segundos.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pegar mensaje'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('capture-text')), text);
    await tester.tap(find.text('Leer mensaje'));
    await settleBackgroundTasks(tester);
  }

  Future<void> tapOn(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> save(WidgetTester tester) async {
    await tapOn(tester, find.text('Guardar formato'));
    await settleBackgroundTasks(tester);
  }

  Finder word(String text) =>
      find.ancestor(of: find.text(text), matching: find.byType(InkWell));

  // Sin "en" ni "a", así que no se sabe el comercio: confianza baja.
  const unclear =
      r'Banco Azul informa: movimiento por $45.900 hecho con RAPPI SAS. '
      'Producto *5678';
  const next =
      r'Banco Azul informa: movimiento por $12.000 hecho con TIENDA D1. '
      'Producto *5678';

  testWidgets('se enseña desde la bandeja y el siguiente se lee solo', (
    tester,
  ) async {
    await pumpHome(tester);
    await openInbox(tester);
    await paste(tester, unclear);
    expect(find.text('Confianza baja'), findsOneWidget);

    await tapOn(tester, find.text('Enseñar formato'));
    await save(tester);
    expect(find.textContaining('Escribe de qué banco'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('teach-issuer')), 'Banco Azul');
    await save(tester);
    expect(find.textContaining('Toca en el mensaje el valor'), findsOneWidget);

    await tapOn(tester, word(r'$45.900'));
    expect(find.text(r'Valor: $45.900'), findsOneWidget);
    await tapOn(tester, find.byKey(const Key('teach-merchant')));
    await tapOn(tester, word('RAPPI'));
    await tapOn(tester, word('SAS.'));
    expect(find.text('Comercio: RAPPI SAS.'), findsOneWidget);
    await save(tester);

    expect(find.text('RAPPI SAS'), findsOneWidget);
    expect(find.text('Confianza alta'), findsOneWidget);
    expect(find.text('Enseñar formato'), findsNothing);
    expect(await count('transactions'), 0);

    await paste(tester, next);
    expect(find.text('TIENDA D1'), findsOneWidget);
    expect(find.text('Confianza alta'), findsNWidgets(2));
    expect(await count('detected_transactions', "layer = 'learned'"), 2);
    await settleBackgroundTasks(tester);
  });

  testWidgets('un mensaje que no se entendió al pegarlo se puede enseñar', (
    tester,
  ) async {
    await pumpHome(tester);
    await openInbox(tester);
    // Sin palabras conocidas ni un valor que se reconozca.
    await paste(
      tester,
      'Banco Azul: operacion lista, total 45900 para MERCADO',
    );
    expect(find.textContaining('No encontramos'), findsOneWidget);
    await tapOn(tester, find.text('Enseñar formato'));
    await tapOn(tester, word('45900'));
    await tester.enterText(find.byKey(const Key('teach-issuer')), 'Banco Azul');
    await save(tester);

    // Se volvió a leer solo, y ya está en la bandeja.
    expect(find.text('Leer mensaje'), findsNothing);
    expect(find.text(r'-$45.900'), findsOneWidget);
    expect(await count('parser_templates', "origin = 'learned'"), 1);
    await settleBackgroundTasks(tester);
  });

  testWidgets('la IA del teléfono ayuda con lo difícil y con la categoría', (
    tester,
  ) async {
    ai
      ..now = DeviceAiStatus.ready
      ..answer = (prompt) => prompt.contains('categoría de gasto')
          ? '{"categoria":"Vivienda"}'
          : r'{"tipo":"gasto","importe":"$45.900","comercio":"LOS PINOS",'
                '"ultimos4":"5678"}';
    await pumpHome(tester);
    await openInbox(tester);
    await paste(tester, unclear.replaceFirst('RAPPI SAS', 'LOS PINOS'));
    await settleBackgroundTasks(tester);

    expect(find.text('LOS PINOS'), findsOneWidget);
    expect(find.text('Confianza media'), findsOneWidget);
    expect(find.text('🏠 Vivienda'), findsOneWidget);
    expect(await count('detected_transactions', "layer = 'deviceAi'"), 1);
    expect(await count('merchant_rules'), 0);

    // Lo sensible no se le muestra.
    final before = ai.asked.length;
    await paste(tester, 'Tu clave dinámica es 483920 para pagar');
    expect(ai.asked, hasLength(before));
  });

  testWidgets('lo que llegó con la app cerrada lo repasa al abrir la bandeja', (
    tester,
  ) async {
    await pumpHome(tester);
    await openInbox(tester);
    await paste(tester, unclear);
    expect(find.text('Confianza baja'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    ai
      ..now = DeviceAiStatus.ready
      ..answer = (_) =>
          r'{"tipo":"gasto","importe":"$45.900","comercio":"RAPPI SAS"}';
    await openInbox(tester);
    await settleBackgroundTasks(tester);
    await settleBackgroundTasks(tester);
    expect(find.text('RAPPI SAS'), findsOneWidget);
    expect(find.text('Confianza media'), findsOneWidget);
  });

  testWidgets('los formatos se descargan, y los enseñados se olvidan', (
    tester,
  ) async {
    await DriftCaptureSettingsRepository(db).saveLearnedTemplate(
      ParserTemplate.fromJson(const {
        'id': 'propia-1',
        'issuer': 'Mi banco',
        'type': 'expense',
        'version': 1,
        'pattern': 'compra {amount}',
      }, origin: TemplateOrigin.learned),
    );
    await pumpHome(tester);
    expect(download.times, 0, reason: 'la captura está apagada');
    final navigator = tester.state<NavigatorState>(
      find.byType(Navigator).first,
    );
    navigator
        .push(MaterialPageRoute<void>(builder: (_) => const CaptureWordsPage()))
        .ignore();
    await settleBackgroundTasks(tester);
    final list = find.byType(Scrollable).last;

    Future<void> search() async {
      final button = find.text('Buscar formatos nuevos');
      await tester.scrollUntilVisible(button, 200, scrollable: list);
      await tester.drag(list, const Offset(0, -200));
      await tester.pumpAndSettle();
      await tester.tap(button);
      await settleBackgroundTasks(tester);
    }

    await search();
    expect(find.textContaining('No pudimos descargar'), findsOneWidget);
    expect(await count('parser_templates', "origin = 'remote'"), 0);

    // Uno malo en el archivo: no se acepta nada.
    download.file =
        '{"templates":[{"id":"x","issuer":"Banco Verde","type":"expense",'
        '"version":1,"pattern":"(a+)+{amount}"}]}';
    await search();
    expect(await count('parser_templates', "origin = 'remote'"), 0);

    download.file =
        '{"templates":[{"id":"x","issuer":"Banco Verde","type":"expense",'
        '"version":1,"pattern":"verde {amount}"}]}';
    await search();
    expect(find.text('Formatos actualizados'), findsOneWidget);
    expect(await count('parser_templates', "origin = 'remote'"), 1);

    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    final forget = find.byTooltip('Olvidar');
    await tester.scrollUntilVisible(forget, 200, scrollable: list);
    await tapOn(tester, forget);
    await tapOn(tester, find.text('Olvidar'));
    await settleBackgroundTasks(tester);
    expect(await count('parser_templates', "origin = 'learned'"), 0);
  });

  testWidgets('con la captura encendida se buscan formatos una vez', (
    tester,
  ) async {
    await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
    await pumpHome(tester);
    await settleBackgroundTasks(tester);
    expect(download.times, 1);
  });

  testWidgets('el texto del mensaje no queda en la base ni en los registros', (
    tester,
  ) async {
    final logs = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => logs.add('$message');
    try {
      await DriftCaptureSettingsRepository(db).setEnabled(enabled: true);
      // También si algo falla al leerlo.
      ai
        ..now = DeviceAiStatus.ready
        ..answer = (prompt) => throw Exception(prompt);
      await pumpHome(tester);
      bridge.arrive(
        RawCapture(
          source: CaptureSource.sms,
          sender: '85540',
          receivedAt: now,
          text:
              r'Banco Azul informa pago por $45.900 desde cuenta 98765432101 '
              r'de JULIANA. Saldo $1.234.567. Ver https://azul.example/abc',
        ),
      );
      await settleBackgroundTasks(tester);
      await settleBackgroundTasks(tester);
      expect(await count('detected_transactions'), 1);

      final stored = StringBuffer();
      for (final table in db.allTables) {
        for (final row in await db.select(table).get()) {
          stored.writeln(row);
        }
      }
      for (final text in ['$stored', logs.join('\n')]) {
        for (final secret in ['98765432101', '1.234.567', 'azul.example']) {
          expect(text, isNot(contains(secret)));
        }
      }
      expect(logs.join('\n'), isNot(contains('JULIANA')));
      expect(logs.join('\n'), isNot(contains('45.900')));
    } finally {
      debugPrint = original;
    }
  });
}

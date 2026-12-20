// Los dos momentos del avatar (D81), cuadro a cuadro y con datos inventados:
//   flutter test tool/avatar_moments_preview_test.dart --dart-define=OUT=<carpeta>
// Opcional: --dart-define=DARK=true.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/data/repositories/drift_account_repository.dart';
import 'package:finanzas_app/data/repositories/drift_detected_repository.dart';
import 'package:finanzas_app/data/repositories/drift_ledger_repository.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_notifications.dart';
import '../test/helpers/fake_security.dart';
import '../test/helpers/settle.dart';
import '../test/helpers/test_database.dart';

// Fuentes reales (Roboto e íconos) que trae el SDK de Flutter.
String get _fonts => [
  Platform.environment['FLUTTER_ROOT']!,
  'bin',
  'cache',
  'artifacts',
  'material_fonts',
].join(Platform.pathSeparator);

Future<void> _loadFonts() async {
  Future<ByteData> read(String name) async => ByteData.sublistView(
    await File('$_fonts${Platform.pathSeparator}$name').readAsBytes(),
  );
  final roboto = FontLoader('Roboto');
  for (final f in [
    'roboto-regular.ttf',
    'roboto-medium.ttf',
    'roboto-bold.ttf',
    'roboto-black.ttf',
  ]) {
    roboto.addFont(read(f));
  }
  await roboto.load();
  // La tipografía de la app (D80).
  final jakarta = FontLoader('PlusJakartaSans');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
    jakarta.addFont(
      File('assets/fonts/PlusJakartaSans-$w.ttf')
          .readAsBytes()
          .then(ByteData.sublistView),
    );
  }
  await jakarta.load();
  await (FontLoader(
    'MaterialIcons',
  )..addFont(read('materialicons-regular.otf'))).load();
}

void main() {
  testWidgets('momentos del avatar', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    const dark = bool.fromEnvironment('DARK');
    debugDisableShadows = false;
    final db = createTestDatabase();
    addTearDown(() => db.close());
    await tester.runAsync(_loadFonts);
    tester.view.physicalSize = const Size(393 * 2.0, 873 * 2.0);
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 64, bottom: 32);
    tester.view.viewPadding = const FakeViewPadding(top: 64, bottom: 32);
    addTearDown(tester.view.reset);
    final detected = DriftDetectedRepository(db, DriftLedgerRepository(db));
    Future<void> detect(String name, int amount) => detected.add(
      ExtractedTransaction(
        source: CaptureSource.sms,
        type: DetectedType.expense,
        amount: Money.major(amount, 'COP'),
        merchant: name,
        merchantKey: name,
        occurredAt: DateTime(2026, 11, 26, 9),
        receivedAt: DateTime(2026, 11, 26, 9),
        confidence: CaptureConfidence.high,
        layer: ExtractionLayer.template,
        fingerprint: name,
      ),
    );
    await tester.runAsync(() async {
      await DriftAccountRepository(db).create(
        AccountInput(
          name: 'Ahorros',
          kind: AccountKind.savings,
          currencyCode: 'COP',
          openingBalance: Money.major(3800000, 'COP'),
          openingDate: LocalDate(2026, 11, 1),
        ),
      );
      final profile = DriftProfileRepository(db);
      await profile.completeOnboarding(
        displayName: 'Ana',
        avatarKey: AvatarConfig.of(AvatarStyle.femaleCurly).key,
      );
      await profile.updateThemePreference(
        dark ? ThemePreference.dark : ThemePreference.light,
      );
    });

    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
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
      ),
    );
    Future<void> shot(String name) => tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await boundary.toImage();
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png')
          .writeAsBytes(png!.buffer.asUint8List(), flush: true);
    });
    Future<void> frames(String name) async {
      for (var i = 1; i <= 12; i++) {
        await tester.pump(const Duration(milliseconds: 200));
        await shot('$name-${'$i'.padLeft(2, '0')}');
      }
      await tester.pumpAndSettle();
      await shot('$name-fin');
    }

    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
    // De a uno: guardar el segundo esperaría a que la pantalla lea el primero.
    await tester.runAsync(() => detect('TIENDA', 45900));
    await frames('19-avatar-inicio');
    await settleBackgroundTasks(tester);
    await tester.runAsync(() => detect('CINE', 30000));
    await tester.pumpAndSettle();
    await shot('19-avatar-inicio-otro');
    await tester.tap(find.byKey(const Key('home-detected-bubble')));
    await tester.pumpAndSettle();
    await shot('20-bandeja');
    await tester.tap(find.byTooltip('Descartar').first);
    await tester.pumpAndSettle();
    await settleBackgroundTasks(tester);
    await tester.tap(find.byTooltip('Descartar').first);
    await frames('21-avatar-bandeja');
    await settleBackgroundTasks(tester);
    debugDisableShadows = true;
  });
}

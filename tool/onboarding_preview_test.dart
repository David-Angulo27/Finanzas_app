// Genera una imagen de cada paso del recorrido inicial para revisarlos
// (D57). No es parte de la suite de pruebas:
//   flutter test tool/onboarding_preview_test.dart --dart-define=OUT=<carpeta>
// Opcional: --dart-define=W=360 --dart-define=H=640 (tamaño en dp) y
// --dart-define=DARK=true.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/features/onboarding/presentation/onboarding_hero.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_models.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_auth.dart';
import '../test/helpers/fake_capture.dart';
import '../test/helpers/fake_notifications.dart';
import '../test/helpers/fake_security.dart';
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
  testWidgets('pasos del recorrido inicial', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    const width = int.fromEnvironment('W', defaultValue: 432);
    const height = int.fromEnvironment('H', defaultValue: 960);
    const dark = bool.fromEnvironment('DARK');
    await tester.runAsync(_loadFonts);
    await tester.runAsync(AvatarModels.warmUp);
    tester.view.physicalSize = const Size(width * 2.0, height * 2.0);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.platformBrightnessTestValue = dark
        ? Brightness.dark
        : Brightness.light;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);

    final db = createTestDatabase();
    addTearDown(db.close);
    final key = GlobalKey();
    await tester.pumpWidget(
      RepaintBoundary(
        key: key,
        child: ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            ...securityOverrides(accountMode: null, auth: FakeAuthService()),
            notificationSchedulerProvider.overrideWithValue(
              FakeNotificationScheduler(),
            ),
            captureBridgeProvider.overrideWithValue(FakeCaptureBridge()),
          ],
          child: const FinanzasApp(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pages = find.byType(PageView);
    Future<void> shot(String name, {bool settle = true}) async {
      await tester.runAsync(() async {
        final context = tester.element(find.byType(Scaffold).first);
        await precacheImage(const AssetImage('assets/brand/logo.png'), context);
      });
      if (settle) await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage();
        final png = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$out/$name.png')
            .writeAsBytes(png!.buffer.asUint8List(), flush: true);
      });
    }

    Future<void> tap(Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    String name(int step) => (step + 1).toString().padLeft(2, '0');
    final next = find.byKey(const Key('onboarding-next'));

    // La bienvenida y lo que hace la app (D110), hasta la cuenta.
    await shot(name(0));
    for (var step = 1; step <= OnboardingSteps.account; step++) {
      await tap(next);
      await shot(name(step));
      // Entre las dos primeras, a mitad del deslizamiento: el avatar toma el
      // teléfono en el aire.
      if (step == OnboardingSteps.firstFeature) {
        final drag = await tester.startGesture(tester.getCenter(pages));
        for (var k = 0; k < 4; k++) {
          await drag.moveBy(const Offset(-width / 9, 0));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await shot('${name(step)}_medio', settle: false);
        await drag.up();
        await tester.pumpAndSettle();
        // Pudo volver solo o pasar al siguiente.
        final at = tester.widget<PageView>(pages).controller!.page!.round();
        if (at != step) await tap(find.byKey(const Key('onboarding-back')));
      }
    }
    // Sin aceptar la política no se puede entrar (D73).
    final tick = find.byKey(const Key('privacy-tick'));
    await tester.ensureVisible(tick);
    await tap(tick);
    await tester.ensureVisible(find.byKey(const Key('welcome-local')));
    await tap(find.byKey(const Key('welcome-local')));
    for (
      var step = OnboardingSteps.avatar;
      step <= OnboardingSteps.pin;
      step++
    ) {
      await shot(name(step));
      final later = find.byKey(const Key('capture-intro-later'));
      if (later.evaluate().isNotEmpty) {
        await tap(later);
      } else if (step < OnboardingSteps.pin) {
        await tap(next);
      }
    }
  });
}

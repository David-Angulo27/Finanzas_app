import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/app/theme/palette.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/features/security/presentation/lock_pad.dart';
import 'package:finanzas_app/features/security/presentation/security_page.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_security.dart';

/// Pantallas de PIN de Ajustes y del recorrido inicial (D65): el mismo
/// teclado del bloqueo, sobre el fondo de la app.
void main() {
  late MemorySecureStore store;
  Object? result;

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 120)),
    );
    await tester.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester tester,
    Future<Object?> Function(BuildContext) page, {
    bool dark = false,
    Size size = const Size(393, 873),
    double textScale = 1,
  }) async {
    result = null;
    store = MemorySecureStore();
    await tester.pumpWidget(const SizedBox());
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(
      () => SecurityRepository(store, testPinHasher).setPin('2580'),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: securityOverrides(store: store),
        child: MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async => result = await page(context),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('abrir'));
    await settle(tester);
  }

  Future<void> type(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(Key('pin-key-$digit')));
      await tester.pump();
    }
    await settle(tester);
  }

  Color background(WidgetTester tester) => tester
      .widget<Material>(
        find
            .ancestor(of: find.byType(LockPad), matching: find.byType(Material))
            .first,
      )
      .color!;

  for (final (name, page) in <(String, Future<Object?> Function(BuildContext))>[
    ('crear', createPin),
    ('verificar', checkCurrentPin),
  ]) {
    testWidgets('$name: fondo blanco en claro y oscuro en oscuro', (
      tester,
    ) async {
      await open(tester, page);
      expect(background(tester), AppPalette.white);
      await open(tester, page, dark: true);
      expect(background(tester), AppPalette.night);
    });

    testWidgets('$name: cabe en pantallas pequeñas y con letra grande', (
      tester,
    ) async {
      for (final size in const [
        Size(288, 512),
        Size(360, 640),
        Size(393, 873),
        Size(800, 1280),
      ]) {
        for (final scale in [1.0, 2.0]) {
          await open(tester, page, size: size, textScale: scale);
          expect(tester.takeException(), isNull, reason: '$size ×$scale');
          expect(find.byKey(const Key('pin-key-0')), findsOneWidget);
        }
      }
    });
  }

  testWidgets('verificar: un PIN incorrecto avisa y deja intentar de nuevo', (
    tester,
  ) async {
    await open(tester, checkCurrentPin);
    await type(tester, '1111');
    expect(find.text('PIN incorrecto.'), findsOneWidget);
    await type(tester, '2580');
    expect(find.byType(LockPad), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('crear: de 4 a 6 dígitos; si no coinciden, empieza de nuevo', (
    tester,
  ) async {
    await open(tester, createPin);
    final next = find.byKey(const Key('pin-continue'));
    bool enabled() => tester.widget<FilledButton>(next).onPressed != null;

    await type(tester, '258');
    expect(enabled(), isFalse);
    await type(tester, '079');
    expect(enabled(), isTrue);
    await tester.tap(next);
    await settle(tester);
    expect(find.text('Repite el PIN'), findsOneWidget);

    await type(tester, '111111');
    expect(
      find.text('Los PIN no coinciden. Empieza de nuevo.'),
      findsOneWidget,
    );
    await type(tester, '258079');
    await tester.tap(next);
    await settle(tester);
    await type(tester, '258079');
    expect(result, '258079');
  });
}

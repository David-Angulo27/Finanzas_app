import 'package:finanzas_app/app/app_lock.dart';
import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/data/security/security_repository.dart';
import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/features/security/presentation/lock_pad.dart';
import 'package:finanzas_app/features/security/presentation/lock_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_auth.dart';
import '../helpers/fake_security.dart';

void main() {
  late MemorySecureStore store;
  late FakeBiometricAuth biometrics;

  setUp(() {
    store = MemorySecureStore();
    biometrics = FakeBiometricAuth(available: true, result: false);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 60)),
      );
      await tester.pump();
    }
  }

  Future<void> pumpLock(
    WidgetTester tester, {
    Size size = const Size(393, 873),
    double textScale = 1,
    String? email,
    Brightness brightness = Brightness.light,
  }) async {
    await tester.pumpWidget(const SizedBox());
    store = MemorySecureStore();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final repo = SecurityRepository(store, testPinHasher);
      await repo.setPin('2580');
      await repo.setBiometrics(enabled: true);
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...securityOverrides(
            store: store,
            biometrics: biometrics,
            accountMode: email == null ? AccountMode.local : AccountMode.google,
            auth: FakeAuthService(
              session: AccountUser(uid: 'uid-prueba', email: email),
            ),
          ),
        ],
        child: MaterialApp(
          theme: brightness == Brightness.dark
              ? AppTheme.dark()
              : AppTheme.light(),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Consumer(
            builder: (context, ref, _) =>
                ref.watch(appLockProvider.select((s) => s.status)) ==
                    LockStatus.locked
                ? const LockScreen()
                : const SizedBox(),
          ),
        ),
      ),
    );
    await settle(tester);
    expect(find.byType(LockScreen), findsOneWidget);
  }

  Future<void> type(WidgetTester tester, String digits) async {
    for (final digit in digits.split('')) {
      await tester.tap(find.byKey(Key('pin-key-$digit')));
      await tester.pump();
    }
  }

  /// Cuántos círculos llenos anuncia.
  Finder dots(int n) => find.bySemanticsLabel('$n de 4 dígitos');

  testWidgets('cabe en pantallas pequeñas y grandes, también con letra '
      'grande', (tester) async {
    for (final size in const [
      Size(320, 568),
      Size(360, 640),
      Size(393, 873),
      Size(800, 1280),
      Size(873, 393),
    ]) {
      for (final scale in [1.0, 2.0]) {
        await pumpLock(
          tester,
          size: size,
          textScale: scale,
          email: 'persona.con.un.correo.larguisimo.de.prueba@ejemplo.com',
        );
        expect(tester.takeException(), isNull, reason: '$size ×$scale');
        for (final key in ['pin-key-0', 'pin-key-9', 'lock-biometrics']) {
          expect(find.byKey(Key(key)), findsOneWidget);
        }
      }
    }
    // En el teléfono de siempre cabe todo sin deslizar.
    await pumpLock(tester);
    expect(
      tester.getBottomLeft(find.text('¿Olvidaste tu PIN?')).dy,
      lessThan(873),
    );
    expect(tester.getSize(find.byKey(const Key('pin-key-5'))).width, 78);
  });

  testWidgets('los círculos se llenan al escribir y "Borrar" los vacía', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpLock(tester);
    expect(dots(0), findsOneWidget);
    await type(tester, '25');
    expect(dots(2), findsOneWidget);
    await tester.tap(find.byKey(const Key('pin-delete')));
    await tester.pump();
    expect(dots(1), findsOneWidget);
    semantics.dispose();
  });

  testWidgets('PIN incorrecto: vibra, sacude los círculos y los vacía; se '
      'puede seguir escribiendo', (tester) async {
    final semantics = tester.ensureSemantics();
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpLock(tester);
    await type(tester, '1111');
    expect(haptics.take(4), List.filled(4, 'HapticFeedbackType.lightImpact'));
    await settle(tester);
    expect(haptics.skip(4), ['HapticFeedbackType.heavyImpact']);
    expect(find.text('PIN incorrecto.'), findsOneWidget);

    final still = tester.getCenter(dots(0)).dx;
    final dot = find
        .descendant(of: find.byType(LockPad), matching: find.byType(Container))
        .first;
    final before = tester.getCenter(dot).dx;
    await tester.pump(const Duration(milliseconds: 35));
    expect(tester.getCenter(dot).dx, isNot(closeTo(before, 1)));
    expect(tester.getCenter(dots(0)).dx, still);

    // Sin esperar a que termine la sacudida.
    await type(tester, '2');
    expect(dots(1), findsOneWidget);
    await type(tester, '580');
    await settle(tester);
    await tester.pumpAndSettle();
    expect(find.byType(LockScreen), findsNothing);
    semantics.dispose();
  });

  testWidgets('muestra el correo de la cuenta, cortado por el centro si no '
      'cabe', (tester) async {
    String shown() => tester
        .widget<Text>(
          find.descendant(
            of: find.byKey(const Key('lock-email')),
            matching: find.byType(Text),
          ),
        )
        .data!;

    await pumpLock(tester, email: 'ana@ejemplo.com');
    expect(shown(), 'ana@ejemplo.com');

    const long =
        'un.correo.electronico.realmente.muy.largo.para.probar@ejemplo.com';
    await pumpLock(tester, size: const Size(320, 640), email: long);
    expect(shown(), contains('…'));
    expect(shown(), startsWith('un.'));
    expect(shown(), endsWith('.com'));
    expect(
      tester.getSize(find.byKey(const Key('lock-email'))).width,
      lessThanOrEqualTo(320 - 64),
    );
  });

  testWidgets('sin cuenta de Google no muestra correo', (tester) async {
    await pumpLock(tester);
    expect(find.byKey(const Key('lock-email')), findsNothing);
    expect(find.text('Ingresa tu código'), findsOneWidget);
  });

  testWidgets('se ve igual con el tema claro y el oscuro', (tester) async {
    Color? background() => tester
        .widget<Scaffold>(find.byKey(const Key('lock-screen')))
        .backgroundColor;
    await pumpLock(tester);
    final light = background();
    await pumpLock(tester, brightness: Brightness.dark);
    expect(background(), light);
  });
}

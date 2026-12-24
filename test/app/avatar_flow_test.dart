import 'package:drift/drift.dart' show Value;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/features/onboarding/presentation/onboarding_hero.dart';
import 'package:finanzas_app/features/profile/avatar/avatar_3d.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/onboarding.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  Future<void> pumpApp(WidgetTester tester) async {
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
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<String?> savedAvatar(WidgetTester tester) async {
    final rows = await tester.runAsync(
      () => db.select(db.userProfileTable).get(),
    );
    return rows!.single.avatarKey;
  }

  testWidgets('crear el avatar en el recorrido: flechas, peinado y colores '
      'se guardan como configuración', (tester) async {
    await pumpApp(tester);
    // Bienvenida y cuenta (ya elegida "sin cuenta"): al paso del avatar.
    for (var i = 0; i < OnboardingSteps.avatar; i++) {
      await tester.tap(find.byKey(const Key('onboarding-next')));
      await tester.pumpAndSettle();
    }
    expect(find.text('Elige y modifica tu avatar'), findsOneWidget);
    expect(find.byType(Avatar3d), findsWidgets);

    Future<void> tapKey(String key) async {
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    // Girar la vista previa no cambia nada guardado.
    await tester.drag(
      find.byKey(const Key('avatar-preview')),
      const Offset(-80, 0),
    );
    await tester.pumpAndSettle();
    // Las flechas pasan por los 4 personajes.
    await tapKey('avatar-next');
    await tapKey('avatar-next');
    await tapKey('avatar-previous');
    await tapKey('avatar-piel-4');
    await tapKey('avatar-cabello-4');
    await tapKey('avatar-ojos-3');

    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);

    expect(await savedAvatar(tester), 'avatar:2:female_straight:4:4:3');
    // En el inicio se ve el avatar, enfocado en la cara.
    expect(find.text('Hola'), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('home-avatar')),
        matching: find.byType(Avatar3d),
      ),
      findsOneWidget,
    );
  });

  testWidgets('cambiar el avatar desde Ajustes; un avatar emoji de antes '
      'pasa al de por defecto', (tester) async {
    await pumpApp(tester);
    await skipOnboarding(tester);
    await settleBackgroundTasks(tester);
    await tester.runAsync(
      () => db
          .update(db.userProfileTable)
          .write(const UserProfileTableCompanion(avatarKey: Value('emoji:🍄'))),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await settleBackgroundTasks(tester);
    expect(find.text('🍄'), findsNothing);
    expect(find.byType(Avatar3d), findsWidgets);

    await tester.tap(find.text('Toca para editar tu perfil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('avatar-style-male_curly')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await settleBackgroundTasks(tester);

    expect(await savedAvatar(tester), 'avatar:2:male_curly:3:0:0');
    expect(find.text('🍄'), findsNothing);
  });
}

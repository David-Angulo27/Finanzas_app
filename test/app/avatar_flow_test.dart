import 'package:drift/drift.dart' show Value;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/features/profile/avatar/voxel_avatar.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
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

  testWidgets('crear el avatar en la bienvenida: peinado y colores se '
      'guardan como configuración', (tester) async {
    await pumpApp(tester);
    expect(find.byType(VoxelAvatar), findsWidgets);

    // (Se desplaza antes de tocar: lo de abajo queda tras los botones fijos.)
    Future<void> tapKey(String key) async {
      await tester.ensureVisible(find.byKey(Key(key)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(key)));
      await tester.pumpAndSettle();
    }

    // Girar la vista previa no cambia nada guardado.
    await tester.drag(
      find.byKey(const Key('avatar-preview')),
      const Offset(-80, 0),
    );
    await tester.pumpAndSettle();
    await tapKey('avatar-style-female_long');
    await tapKey('avatar-piel-4');
    await tapKey('avatar-cabello-4');
    await tapKey('avatar-ojos-3');

    await tester.enterText(find.byType(TextField), 'Ana');
    await tester.tap(find.text('Empezar'));
    await settleBackgroundTasks(tester);

    expect(await savedAvatar(tester), 'voxel:1:female_long:4:4:3');
    // En el inicio se ve el avatar, enfocado en la cara.
    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(find.bySemanticsLabel('Avatar'), findsWidgets);
  });

  testWidgets('cambiar el avatar desde Ajustes; un avatar emoji de antes se '
      'sigue mostrando', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.text('Omitir por ahora'));
    await settleBackgroundTasks(tester);
    await tester.runAsync(
      () => db
          .update(db.userProfileTable)
          .write(const UserProfileTableCompanion(avatarKey: Value('emoji:🍄'))),
    );
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Ajustes'),
      ),
    );
    await settleBackgroundTasks(tester);
    expect(find.text('🍄'), findsOneWidget);

    await tester.tap(find.text('Toca para editar tu perfil'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('avatar-style-male_curly')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar'));
    await tester.tap(find.text('Guardar'));
    await settleBackgroundTasks(tester);

    expect(await savedAvatar(tester), 'voxel:1:male_curly:2:1:1');
    expect(find.text('🍄'), findsNothing);
  });
}

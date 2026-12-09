import 'dart:io';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/features/security/presentation/brand_intro.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/settle.dart';

void main() {
  late Directory root;

  setUp(() => root = Directory.systemTemp.createTempSync('finanzas_db_error'));
  tearDown(() {
    // En Windows SQLite puede retener el archivo dañado; es una carpeta
    // temporal, así que no importa si queda.
    try {
      root.deleteSync(recursive: true);
    } on FileSystemException {
      // Ignorado a propósito.
    }
  });

  testWidgets('si la base no abre, el error se ve de inmediato (sin quedarse '
      'cargando) y "Reintentar" la vuelve a abrir', (tester) async {
    var file = File('${root.path}/danada.sqlite')
      ..writeAsStringSync('esto no es una base de datos' * 50);
    final opened = <AppDatabase>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWith((ref) {
            final db = AppDatabase(
              DatabaseConnection(
                NativeDatabase(file),
                closeStreamsSynchronously: true,
              ),
            );
            opened.add(db);
            ref.onDispose(db.close);
            return db;
          }),
          ...securityOverrides(),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );

    Future<void> settle() async {
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    // Antes eran ~40 s de reintentos silenciosos; ahora, menos de 1 s.
    await settle();
    expect(find.text('No se pudieron abrir tus datos'), findsOneWidget);
    expect(opened, hasLength(1));
    // La animación de entrada también termina si la base no abre.
    for (var i = 0; i < 3; i++) {
      await settle();
    }
    expect(find.byType(BrandIntro), findsNothing);

    // El problema se resuelve (por ejemplo, se liberó espacio) y se reintenta.
    file = File('${root.path}/sana.sqlite');
    await tester.tap(find.byKey(const Key('db-error-retry')));
    await settle();
    expect(opened, hasLength(2));
    expect(find.text('No se pudieron abrir tus datos'), findsNothing);
    expect(find.text('¡Bienvenido a Hoymoni!'), findsOneWidget);

    await settleBackgroundTasks(tester);
  });
}

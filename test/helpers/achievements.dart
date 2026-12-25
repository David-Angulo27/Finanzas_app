import 'package:drift/drift.dart' show Variable;
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/domain/achievements/achievement.dart';
import 'package:flutter_test/flutter_test.dart';

import 'settle.dart';

/// Cuántas veces está ganado [achievement] (0 si aún no), después de dejar
/// terminar el cálculo de los logros (D109, D111).
Future<int> earnedCount(
  WidgetTester tester,
  AppDatabase db,
  Achievement achievement,
) async {
  await settleBackgroundTasks(tester);
  final row = await tester.runAsync(
    () => db
        .customSelect(
          'SELECT count FROM achievements WHERE key = ?',
          variables: [Variable.withString(achievement.name)],
        )
        .getSingleOrNull(),
  );
  return row?.read<int>('count') ?? 0;
}

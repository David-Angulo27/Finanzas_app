import 'package:drift/drift.dart';

import '../../domain/reminders/reminder_planner.dart';
import '../database/app_database.dart';

final class DriftNotificationLog implements NotificationLog {
  const DriftNotificationLog(this._db);

  final AppDatabase _db;

  @override
  Future<Set<String>> sentKeys() async => {
    for (final r in await _db.select(_db.notificationLogTable).get()) r.key,
  };

  @override
  Future<bool> markSent(String key) async {
    // Filas afectadas: 1 si se insertó, 0 si la clave ya existía.
    final n = await _db.customUpdate(
      'INSERT OR IGNORE INTO notification_log (key) VALUES (?)',
      variables: [Variable.withString(key)],
      updates: {_db.notificationLogTable},
      updateKind: UpdateKind.insert,
    );
    return n > 0;
  }
}

import 'package:drift/drift.dart';

import '../../domain/reminders/notification_preferences.dart';
import '../database/app_database.dart';

final class DriftNotificationPreferences
    implements NotificationPreferencesRepository {
  const DriftNotificationPreferences(this._db);

  final AppDatabase _db;

  $NotificationPreferencesTableTable get _table =>
      _db.notificationPreferencesTable;

  @override
  Stream<NotificationPreferences> watch() =>
      (_db.select(_table)..where((p) => p.id.equals(1))).watchSingle().map(
        (r) => NotificationPreferences(
          sms: r.sms,
          wallet: r.wallet,
          matches: r.matches,
          recurring: r.recurring,
          backup: r.backup,
          other: r.other,
          backupWeekday: r.backupWeekday,
          backupMinute: r.backupMinute,
        ),
      );

  @override
  Future<void> save(NotificationPreferences p) =>
      (_db.update(_table)..where((t) => t.id.equals(1))).write(
        NotificationPreferencesTableCompanion(
          sms: Value(p.sms),
          wallet: Value(p.wallet),
          matches: Value(p.matches),
          recurring: Value(p.recurring),
          backup: Value(p.backup),
          other: Value(p.other),
          backupWeekday: Value(p.backupWeekday),
          backupMinute: Value(p.backupMinute),
          updatedAt: Value(DateTime.now()),
        ),
      );
}

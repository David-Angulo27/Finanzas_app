import 'package:drift/drift.dart';

import '../../domain/achievements/achievement.dart';
import '../database/app_database.dart';

final class DriftAchievementRepository implements AchievementRepository {
  const DriftAchievementRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<AchievementRecord>> watchAll() =>
      _db.select(_db.achievementTable).watch().map(_toDomain);

  @override
  Future<void> record(Map<Achievement, int> computed, DateTime now) =>
      _db.transaction(() async {
        final stored = _toDomain(await _db.select(_db.achievementTable).get());
        final next = AchievementRules.update(stored, computed, now);
        final before = {for (final r in stored) r.achievement: r};
        for (final r in next) {
          final old = before[r.achievement];
          if (old != null &&
              old.count == r.count &&
              old.celebrated == r.celebrated &&
              old.earnedAt == r.earnedAt) {
            continue;
          }
          await _db
              .into(_db.achievementTable)
              .insertOnConflictUpdate(
                AchievementTableCompanion.insert(
                  key: r.achievement.name,
                  count: Value(r.count),
                  celebrated: Value(r.celebrated),
                  earnedAt: Value(r.earnedAt),
                  updatedAt: Value(now),
                ),
              );
        }
      });

  @override
  Future<void> markCelebrated() => _db.customUpdate(
    'UPDATE achievements SET celebrated = count, updated_at = ? '
    'WHERE celebrated <> count',
    variables: [Variable.withDateTime(DateTime.now())],
    updates: {_db.achievementTable},
    updateKind: UpdateKind.update,
  );

  /// Un logro que esta versión no conoce (de una copia más nueva) se ignora.
  static List<AchievementRecord> _toDomain(List<AchievementRow> rows) => [
    for (final row in rows)
      if (Achievement.byName(row.key) case final a?)
        AchievementRecord(
          achievement: a,
          count: row.count,
          celebrated: row.celebrated,
          earnedAt: row.earnedAt,
        ),
  ];
}

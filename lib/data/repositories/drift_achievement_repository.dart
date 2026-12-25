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
  Future<void> unlock(Achievement achievement, DateTime now) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _db.achievementTable,
        )..where((t) => t.key.equals(achievement.name))).getSingleOrNull();
        if (row != null && row.count > 0) return;
        await _db
            .into(_db.achievementTable)
            .insertOnConflictUpdate(
              AchievementTableCompanion.insert(
                key: achievement.name,
                count: const Value(1),
                celebrated: Value(row?.celebrated ?? 0),
                earnedAt: Value(now),
                updatedAt: Value(now),
              ),
            );
      });

  /// Solo si existe algo, nunca qué es. Lo de movimientos eliminados no
  /// cuenta.
  @override
  Stream<AchievementTraces> watchTraces() => _db
      .customSelect(
        'SELECT '
        'EXISTS (SELECT 1 FROM invoices i JOIN transactions t '
        'ON t.id = i.transaction_id WHERE t.deleted_at IS NULL) AS invoice, '
        'EXISTS (SELECT 1 FROM attachments a JOIN transactions t '
        'ON t.id = a.transaction_id WHERE t.deleted_at IS NULL) AS attachment, '
        'EXISTS (SELECT 1 FROM reconciliations) AS reconciliation, '
        'EXISTS (SELECT 1 FROM shared_expense_parts) AS shared_expense',
        readsFrom: {
          _db.invoiceTable,
          _db.attachmentTable,
          _db.transactionTable,
          _db.reconciliationTable,
          _db.sharedExpensePartTable,
        },
      )
      .watchSingle()
      .map(
        (row) => AchievementTraces(
          invoice: row.read<bool>('invoice'),
          attachment: row.read<bool>('attachment'),
          reconciliation: row.read<bool>('reconciliation'),
          sharedExpense: row.read<bool>('shared_expense'),
        ),
      );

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

import 'package:drift/drift.dart';

import '../../domain/capture/capture_settings.dart';
import '../../domain/capture/merchant_catalog.dart';
import '../database/app_database.dart';

final class DriftCaptureSettingsRepository
    implements CaptureSettingsRepository {
  const DriftCaptureSettingsRepository(this._db);

  final AppDatabase _db;

  $CapturePreferencesTableTable get _prefs => _db.capturePreferencesTable;
  $MerchantRuleTableTable get _rules => _db.merchantRuleTable;

  @override
  Stream<CapturePreferences> watchPreferences() =>
      (_db.select(_prefs)..where((p) => p.id.equals(1))).watchSingle().map(
        (r) => CapturePreferences(
          isEnabled: r.isEnabled,
          smsEnabled: r.smsEnabled,
          walletEnabled: r.walletEnabled,
          inboxFirstSeenAt: r.inboxFirstSeenAt,
          inboxOpenedAt: r.inboxOpenedAt,
          introSeenAt: r.introSeenAt,
        ),
      );

  @override
  Future<void> markInboxSeen(DateTime now) =>
      (_db.update(_prefs)..where((p) => p.inboxFirstSeenAt.isNull())).write(
        CapturePreferencesTableCompanion(inboxFirstSeenAt: Value(now)),
      );

  @override
  Future<void> markInboxOpened(DateTime now) =>
      (_db.update(_prefs)..where((p) => p.inboxOpenedAt.isNull())).write(
        CapturePreferencesTableCompanion(inboxOpenedAt: Value(now)),
      );

  @override
  Stream<List<MerchantRule>> watchMerchantRules() =>
      (_db.select(
        _rules,
      )..orderBy([(r) => OrderingTerm.asc(r.name)])).watch().map(
        (rows) => [
          for (final r in rows)
            MerchantRule(
              merchantKey: r.merchantKey,
              name: r.name,
              categoryId: r.categoryId,
              accountId: r.accountId,
            ),
        ],
      );

  @override
  Future<void> saveMerchantRule(MerchantRule rule) => _db
      .into(_rules)
      .insertOnConflictUpdate(
        MerchantRuleTableCompanion.insert(
          merchantKey: rule.merchantKey,
          name: rule.name,
          categoryId: Value(rule.categoryId),
          accountId: Value(rule.accountId),
          updatedAt: Value(DateTime.now()),
        ),
      );

  @override
  Future<void> deleteMerchantRule(String merchantKey) => (_db.delete(
    _rules,
  )..where((r) => r.merchantKey.equals(merchantKey))).go();
}

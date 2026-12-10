import 'package:drift/drift.dart';

import '../../domain/capture/capture_settings.dart';
import '../../domain/capture/generic_extractor.dart';
import '../../domain/capture/merchant_catalog.dart';
import '../../domain/capture/merchant_names.dart';
import '../../domain/capture/recurring_matcher.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';

final class DriftCaptureSettingsRepository
    implements CaptureSettingsRepository {
  const DriftCaptureSettingsRepository(this._db);

  final AppDatabase _db;

  $CapturePreferencesTableTable get _prefs => _db.capturePreferencesTable;
  $KeywordRuleTableTable get _keywords => _db.keywordRuleTable;
  $MerchantRuleTableTable get _rules => _db.merchantRuleTable;
  $RecurringAliasTableTable get _aliases => _db.recurringAliasTable;

  @override
  Stream<CapturePreferences> watchPreferences() =>
      (_db.select(_prefs)..where((p) => p.id.equals(1))).watchSingle().map(
        (r) => CapturePreferences(
          isEnabled: r.isEnabled,
          smsEnabled: r.smsEnabled,
          walletEnabled: r.walletEnabled,
          directSms: r.directSmsEnabled,
          smsApps: switch (r.packages) {
            null => ListenedApps.smsNames.keys.toSet(),
            final apps => {
              for (final a in apps.split(','))
                if (a.isNotEmpty) a,
            },
          },
          tolerance: RecurringTolerance(
            percent: r.tolerancePercent,
            days: r.windowDays,
          ),
          inboxFirstSeenAt: r.inboxFirstSeenAt,
          inboxOpenedAt: r.inboxOpenedAt,
          introSeenAt: r.introSeenAt,
        ),
      );

  Future<void> _write(CapturePreferencesTableCompanion changes) =>
      (_db.update(_prefs)..where((p) => p.id.equals(1))).write(
        changes.copyWith(updatedAt: Value(DateTime.now())),
      );

  @override
  Future<void> setEnabled({required bool enabled}) =>
      _write(CapturePreferencesTableCompanion(isEnabled: Value(enabled)));

  @override
  Future<void> setSmsEnabled({required bool enabled}) =>
      _write(CapturePreferencesTableCompanion(smsEnabled: Value(enabled)));

  @override
  Future<void> setWalletEnabled({required bool enabled}) =>
      _write(CapturePreferencesTableCompanion(walletEnabled: Value(enabled)));

  @override
  Future<void> setDirectSms({required bool enabled}) => _write(
    CapturePreferencesTableCompanion(directSmsEnabled: Value(enabled)),
  );

  @override
  Future<void> setSmsApps(Set<String> apps) {
    final known = ListenedApps.smsNames.keys;
    if (apps.any((a) => !known.contains(a) && !ListenedApps.isValid(a))) {
      throw const DomainException('No parece el nombre interno de una app.');
    }
    return _write(
      CapturePreferencesTableCompanion(packages: Value(apps.join(','))),
    );
  }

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
  Future<void> markIntroSeen(DateTime now) =>
      (_db.update(_prefs)..where((p) => p.introSeenAt.isNull())).write(
        CapturePreferencesTableCompanion(introSeenAt: Value(now)),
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

  @override
  Stream<List<CaptureKeyword>> watchKeywords() =>
      (_db.select(
        _keywords,
      )..orderBy([(k) => OrderingTerm.asc(k.word)])).watch().map(
        (rows) => [
          for (final r in rows)
            CaptureKeyword(r.word, r.type, isActive: r.isActive),
        ],
      );

  @override
  Future<void> saveKeyword(CaptureKeyword keyword) async {
    final word = CaptureKeyword.clean(keyword.word);
    if (word == null) {
      throw const DomainException(
        'Escribe una palabra de al menos 3 letras, sin símbolos.',
      );
    }
    await _db
        .into(_keywords)
        .insertOnConflictUpdate(
          KeywordRuleTableCompanion.insert(
            word: word,
            type: keyword.type,
            isActive: Value(keyword.isActive),
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  @override
  Future<void> deleteKeyword(String word) =>
      (_db.delete(_keywords)..where((k) => k.word.equals(word))).go();

  @override
  Future<void> setTolerance(RecurringTolerance tolerance) => _write(
    CapturePreferencesTableCompanion(
      tolerancePercent: Value(tolerance.percent),
      windowDays: Value(tolerance.days),
    ),
  );

  @override
  Stream<Map<String, Set<String>>> watchRecurringAliases() =>
      (_db.select(
        _aliases,
      )..orderBy([(a) => OrderingTerm.asc(a.alias)])).watch().map((rows) {
        final byRule = <String, Set<String>>{};
        for (final r in rows) {
          byRule.putIfAbsent(r.ruleId, () => {}).add(r.alias);
        }
        return byRule;
      });

  @override
  Future<void> saveRecurringAlias(String ruleId, String alias) async {
    final key = MerchantNames.normalize(alias);
    if (key.isEmpty) {
      throw const DomainException('Escribe el nombre con el que llega.');
    }
    await _db
        .into(_aliases)
        .insertOnConflictUpdate(
          RecurringAliasTableCompanion.insert(
            ruleId: ruleId,
            alias: key.length > 60 ? key.substring(0, 60) : key,
          ),
        );
  }

  @override
  Future<void> deleteRecurringAlias(String ruleId, String alias) => (_db.delete(
    _aliases,
  )..where((a) => a.ruleId.equals(ruleId) & a.alias.equals(alias))).go();
}

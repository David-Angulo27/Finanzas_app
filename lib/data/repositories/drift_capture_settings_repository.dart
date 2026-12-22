import 'dart:convert';

import 'package:drift/drift.dart';

import '../../domain/capture/capture_settings.dart';
import '../../domain/capture/generic_extractor.dart';
import '../../domain/capture/merchant_catalog.dart';
import '../../domain/capture/merchant_names.dart';
import '../../domain/capture/parser_template.dart';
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
  $ParserTemplateTableTable get _templates => _db.parserTemplateTable;
  $RecurringAliasTableTable get _aliases => _db.recurringAliasTable;

  @override
  Stream<CapturePreferences> watchPreferences() =>
      (_db.select(_prefs)..where((p) => p.id.equals(1))).watchSingle().map(
        (r) => CapturePreferences(
          isEnabled: r.isEnabled,
          smsEnabled: r.smsEnabled,
          walletEnabled: r.walletEnabled,
          bankApps: r.bankApps,
          smsInvitePending: r.smsInvitePending,
          tolerance: RecurringTolerance(
            percent: r.tolerancePercent,
            days: r.windowDays,
          ),
          inboxFirstSeenAt: r.inboxFirstSeenAt,
          inboxOpenedAt: r.inboxOpenedAt,
          introSeenAt: r.introSeenAt,
          homeIntroShows: r.homeIntroShows,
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
  Future<void> setBankApps(Set<String> apps) {
    for (final app in apps) {
      if (ListenedApps.isMessaging(app)) {
        throw const DomainException(
          'Es una app de mensajes. Para los SMS de tu banco, activa "SMS".',
        );
      }
      if (!ListenedApps.isValid(app)) {
        throw const DomainException('No parece el nombre interno de una app.');
      }
    }
    return _write(CapturePreferencesTableCompanion(bankApps: Value(apps)));
  }

  @override
  Future<void> markSmsInviteSeen() => _write(
    const CapturePreferencesTableCompanion(smsInvitePending: Value(false)),
  );

  @override
  Future<void> markInboxSeen(DateTime now) =>
      (_db.update(_prefs)..where((p) => p.inboxFirstSeenAt.isNull())).write(
        CapturePreferencesTableCompanion(inboxFirstSeenAt: Value(now)),
      );

  @override
  Future<void> countHomeIntro() => _db.customUpdate(
    'UPDATE capture_preferences SET home_intro_shows = '
    'MIN(home_intro_shows + 1, ?) WHERE id = 1',
    variables: [Variable.withInt(CapturePreferences.homeIntroLimit)],
    updates: {_prefs},
  );

  @override
  Future<void> finishHomeIntro() => _write(
    const CapturePreferencesTableCompanion(
      homeIntroShows: Value(CapturePreferences.homeIntroLimit),
    ),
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
  Stream<List<ParserTemplate>> watchTemplates() =>
      (_db.select(_templates)..orderBy([
            // Entre dos enseñados, manda el último.
            (t) => OrderingTerm.desc(t.createdAt),
            (t) => OrderingTerm.desc(t.id),
          ]))
          .watch()
          .map((rows) => [for (final r in rows) ?_template(r)]);

  /// Si uno se dañó, se ignora: los demás siguen sirviendo.
  static ParserTemplate? _template(ParserTemplateRow row) {
    try {
      final json = jsonDecode(row.definition);
      return json is Map<String, Object?>
          ? ParserTemplate.fromJson(json, origin: row.origin)
          : null;
    } on FormatException {
      return null;
    }
  }

  static ParserTemplateTableCompanion _templateRow(ParserTemplate t) =>
      ParserTemplateTableCompanion.insert(
        id: t.id,
        issuer: t.issuer,
        origin: t.origin,
        version: t.version,
        definition: jsonEncode(t.toJson()),
      );

  @override
  Future<void> saveLearnedTemplate(ParserTemplate template) {
    if (template.origin != TemplateOrigin.learned) {
      throw ArgumentError.value(template.origin, 'template');
    }
    return _db.into(_templates).insertOnConflictUpdate(_templateRow(template));
  }

  @override
  Future<void> deleteLearnedTemplate(String id) =>
      (_db.delete(_templates)..where(
            (t) =>
                t.id.equals(id) & t.origin.equalsValue(TemplateOrigin.learned),
          ))
          .go();

  @override
  Future<void> replaceDownloaded(List<ParserTemplate> templates) =>
      _db.transaction(() async {
        await (_db.delete(
          _templates,
        )..where((t) => t.origin.equalsValue(TemplateOrigin.remote))).go();
        await _db.batch(
          (b) => b.insertAll(_templates, templates.map(_templateRow)),
        );
      });

  @override
  Future<DateTime?> downloadedAt() async {
    final last = _templates.createdAt.max();
    final row =
        await (_db.selectOnly(_templates)
              ..addColumns([last])
              ..where(_templates.origin.equalsValue(TemplateOrigin.remote)))
            .getSingle();
    return row.read(last)?.toLocal();
  }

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

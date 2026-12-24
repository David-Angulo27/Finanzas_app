import 'package:drift/drift.dart';

import '../../domain/profile/user_profile.dart';
import '../database/app_database.dart';

final class DriftProfileRepository implements ProfileRepository {
  const DriftProfileRepository(this._db);

  final AppDatabase _db;

  SimpleSelectStatement<$UserProfileTableTable, UserProfileRow> get _query =>
      _db.select(_db.userProfileTable)..where((t) => t.id.equals(1));

  @override
  Stream<UserProfile> watch() => _query.watchSingle().map(_toDomain);

  @override
  Future<UserProfile> get() async => _toDomain(await _query.getSingle());

  @override
  Future<void> completeOnboarding({String? displayName, String? avatarKey}) =>
      _db.transaction(() async {
        await _update(
          UserProfileTableCompanion(
            displayName: Value(_cleanName(displayName)),
            avatarKey: Value(avatarKey),
            onboardingCompleted: const Value(true),
          ),
        );
        // El recorrido ya presenta la captura: no repetirla como novedad.
        await (_db.update(
          _db.capturePreferencesTable,
        )..where((p) => p.introSeenAt.isNull())).write(
          CapturePreferencesTableCompanion(introSeenAt: Value(DateTime.now())),
        );
      });

  @override
  Future<void> updateProfile({String? displayName, String? avatarKey}) =>
      _update(
        UserProfileTableCompanion(
          displayName: Value(_cleanName(displayName)),
          avatarKey: Value(avatarKey),
        ),
      );

  @override
  Future<void> updateMainCurrency(String currencyCode) =>
      _update(UserProfileTableCompanion(mainCurrencyCode: Value(currencyCode)));

  @override
  Future<void> updateThemePreference(ThemePreference preference) =>
      _update(UserProfileTableCompanion(themePreference: Value(preference)));

  @override
  Future<void> setNotificationsEnabled({required bool enabled}) =>
      _update(UserProfileTableCompanion(notificationsEnabled: Value(enabled)));

  @override
  Future<void> setAutoExchangeRates({required bool enabled}) =>
      _update(UserProfileTableCompanion(autoExchangeRates: Value(enabled)));

  @override
  Future<void> setCelebrateAchievements({required bool enabled}) =>
      _update(UserProfileTableCompanion(celebrateAchievements: Value(enabled)));

  Future<void> _update(UserProfileTableCompanion changes) async {
    final rows =
        await (_db.update(_db.userProfileTable)..where((t) => t.id.equals(1)))
            .write(changes.copyWith(updatedAt: Value(DateTime.now())));
    if (rows != 1) {
      throw StateError('No existe el perfil (id = 1) en la base de datos');
    }
  }

  static String? _cleanName(String? name) {
    final trimmed = name?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  static UserProfile _toDomain(UserProfileRow row) => UserProfile(
    displayName: row.displayName,
    avatarKey: row.avatarKey,
    mainCurrencyCode: row.mainCurrencyCode,
    themePreference: row.themePreference,
    onboardingCompleted: row.onboardingCompleted,
    notificationsEnabled: row.notificationsEnabled,
    autoExchangeRates: row.autoExchangeRates,
    celebrateAchievements: row.celebrateAchievements,
  );
}

import 'package:drift/drift.dart';

import '../../../domain/profile/user_profile.dart';
import 'common.dart';
import 'currencies_table.dart';

/// Perfil del usuario. Es una tabla de una sola fila (id = 1): la app es
/// personal y local, pero tenerlo en la base de datos hace que el perfil viaje
/// dentro de los backups.
@DataClassName('UserProfileRow')
class UserProfileTable extends Table with AuditColumns {
  @override
  String get tableName => 'user_profile';

  IntColumn get id => integer()();
  TextColumn get displayName => text().withLength(max: 60).nullable()();
  TextColumn get avatarKey => text().nullable()();
  TextColumn get mainCurrencyCode => text()
      .references(CurrencyTable, #code)
      .withDefault(const Constant('COP'))();
  TextColumn get themePreference => textEnum<ThemePreference>().withDefault(
    Constant(ThemePreference.system.name),
  )();
  BoolColumn get onboardingCompleted =>
      boolean().withDefault(const Constant(false))();

  /// Recordatorios y avisos del sistema (v4).
  BoolColumn get notificationsEnabled =>
      boolean().withDefault(const Constant(true))();

  /// Tasas de cambio de referencia automáticas (v15, D93).
  BoolColumn get autoExchangeRates =>
      boolean().withDefault(const Constant(true))();

  /// Celebrar en Inicio cada logro ganado (v23, D109).
  BoolColumn get celebrateAchievements =>
      boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => ['CHECK (id = 1)'];
}

/// Preferencia de tema. Se guarda por nombre (`system`, `light`, `dark`), así
/// que reordenar el enum no corrompe datos existentes.
enum ThemePreference { system, light, dark }

/// Perfil del usuario tal como lo ve el resto de la app (independiente de Drift).
final class UserProfile {
  const UserProfile({
    required this.displayName,
    required this.avatarKey,
    required this.mainCurrencyCode,
    required this.themePreference,
    required this.onboardingCompleted,
    this.notificationsEnabled = true,
    this.autoExchangeRates = true,
    this.celebrateAchievements = true,
  });

  final String? displayName;
  final String? avatarKey;
  final String mainCurrencyCode;
  final ThemePreference themePreference;
  final bool onboardingCompleted;
  final bool notificationsEnabled;

  /// Tasas de cambio de referencia automáticas (D93).
  final bool autoExchangeRates;

  /// Celebrar en Inicio cada logro ganado (D109).
  final bool celebrateAchievements;
}

/// Contrato de acceso al perfil. La implementación vive en la capa de datos.
abstract interface class ProfileRepository {
  Stream<UserProfile> watch();

  Future<UserProfile> get();

  /// Termina el recorrido inicial (D57). Todo es opcional: el nombre (el de
  /// Google, si entró con su cuenta), el avatar y la moneda se cambian
  /// después en Ajustes.
  Future<void> completeOnboarding({String? displayName, String? avatarKey});

  Future<void> updateProfile({String? displayName, String? avatarKey});

  Future<void> updateMainCurrency(String currencyCode);

  Future<void> updateThemePreference(ThemePreference preference);

  Future<void> setNotificationsEnabled({required bool enabled});

  Future<void> setAutoExchangeRates({required bool enabled});

  Future<void> setCelebrateAchievements({required bool enabled});
}

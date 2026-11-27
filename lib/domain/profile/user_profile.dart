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
  });

  final String? displayName;
  final String? avatarKey;
  final String mainCurrencyCode;
  final ThemePreference themePreference;
  final bool onboardingCompleted;
  final bool notificationsEnabled;
}

/// Contrato de acceso al perfil. La implementación vive en la capa de datos.
abstract interface class ProfileRepository {
  Stream<UserProfile> watch();

  Future<UserProfile> get();

  /// Termina la configuración inicial. Todos los campos son opcionales:
  /// el usuario puede omitir y configurarlo después.
  Future<void> completeOnboarding({
    String? displayName,
    String? avatarKey,
    String? mainCurrencyCode,
  });

  Future<void> updateProfile({String? displayName, String? avatarKey});

  Future<void> updateMainCurrency(String currencyCode);

  Future<void> updateThemePreference(ThemePreference preference);

  Future<void> setNotificationsEnabled({required bool enabled});
}

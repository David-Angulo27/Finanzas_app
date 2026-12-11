/// Cuenta de Hoymoni (D56): la cuenta de Google solo identifica a la
/// persona. Los datos financieros siguen en el teléfono; iniciar sesión no
/// sube nada.
library;

/// Persona identificada con Google. Solo datos de perfil: nunca tokens.
final class AccountUser {
  const AccountUser({
    required this.uid,
    this.displayName,
    this.email,
    this.photoUrl,
  });

  /// Identificador estable de Firebase Authentication.
  final String uid;
  final String? displayName;
  final String? email;
  final String? photoUrl;

  /// Nombre para mostrar: el de Google, o el correo si no hay nombre.
  String get label => displayName?.trim().isNotEmpty == true
      ? displayName!.trim()
      : (email ?? 'Cuenta de Google');

  /// El correo tapado, para la pantalla de bloqueo: "an•••@ejemplo.com".
  String? get maskedEmail {
    final email = this.email;
    if (email == null) return null;
    final at = email.indexOf('@');
    if (at < 1) return null;
    final shown = email.substring(0, at > 2 ? 2 : 1);
    return '$shown•••${email.substring(at)}';
  }

  /// Primer nombre, para proponerlo en la configuración inicial.
  String? get firstName {
    final name = displayName?.trim();
    if (name == null || name.isEmpty) return null;
    return name.split(RegExp(r'\s+')).first;
  }
}

/// Cómo eligió entrar la persona en este teléfono.
enum AccountMode {
  /// Aún no eligió: se muestra la bienvenida.
  undecided,

  /// Con su cuenta de Google.
  google,

  /// Sin cuenta: todo funciona igual, solo en este teléfono.
  local;

  static AccountMode byName(String? name) => AccountMode.values.firstWhere(
    (m) => m.name == name,
    orElse: () => AccountMode.undecided,
  );
}

/// Por qué falló el inicio de sesión.
enum AuthErrorKind {
  /// La persona cerró la ventana de Google: no es un error que mostrar.
  cancelled,

  /// Sin conexión o Google no respondió.
  network,

  /// Esta versión de la app no tiene configurado Firebase.
  notConfigured,

  /// La cuenta está deshabilitada en Firebase.
  accountDisabled,

  /// Al confirmar para eliminar la cuenta, eligió otra cuenta de Google.
  wrongAccount,

  /// Cualquier otro problema.
  unknown,
}

final class AuthException implements Exception {
  const AuthException(this.kind);

  final AuthErrorKind kind;

  @override
  String toString() => 'AuthException(${kind.name})';
}

abstract final class AccountRules {
  /// ¿Hay que mostrar la bienvenida? Si eligió Google y la sesión ya no
  /// existe (cerró sesión, o Google la revocó), se vuelve a la bienvenida;
  /// mientras Firebase aún no responde se asume la sesión guardada, para no
  /// mostrar la bienvenida un instante al abrir.
  static bool needsWelcome({
    required AccountMode mode,
    required bool sessionKnown,
    required AccountUser? user,
  }) => switch (mode) {
    AccountMode.undecided => true,
    AccountMode.local => false,
    AccountMode.google => sessionKnown && user == null,
  };

  /// Mensaje para la persona; `null` si no hay que mostrar nada (canceló).
  static String? message(AuthErrorKind kind) => switch (kind) {
    AuthErrorKind.cancelled => null,
    AuthErrorKind.network =>
      'No hay conexión. Puedes continuar sin cuenta e iniciar sesión '
          'después en Ajustes.',
    AuthErrorKind.notConfigured =>
      'El inicio con Google no está disponible en esta versión de Hoymoni. '
          'Puedes continuar sin cuenta.',
    AuthErrorKind.accountDisabled =>
      'Esta cuenta de Google no puede entrar a Hoymoni.',
    AuthErrorKind.wrongAccount =>
      'Elige la misma cuenta de Google con la que entraste.',
    AuthErrorKind.unknown =>
      'No se pudo iniciar sesión con Google. Inténtalo de nuevo.',
  };

  /// Mensaje cuando no se pudo eliminar la cuenta (nada se borró); `null` si
  /// la persona canceló.
  static String? deleteMessage(AuthErrorKind kind) => switch (kind) {
    AuthErrorKind.cancelled => null,
    AuthErrorKind.network =>
      'No hay conexión: eliminar la cuenta necesita internet. No se borró '
          'nada.',
    AuthErrorKind.wrongAccount =>
      'Elegiste otra cuenta de Google. Para eliminar tu cuenta de Hoymoni, '
          'elige la misma con la que entraste. No se borró nada.',
    AuthErrorKind.notConfigured ||
    AuthErrorKind.accountDisabled ||
    AuthErrorKind.unknown =>
      'No se pudo eliminar la cuenta. Inténtalo de nuevo; no se borró nada.',
  };
}

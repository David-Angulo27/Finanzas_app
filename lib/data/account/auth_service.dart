import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:google_sign_in/google_sign_in.dart';

import '../../domain/account/account.dart';
import '../security/secure_store.dart';

/// Inicio de sesión (D56). Solo identifica a la persona: no lee ni sube
/// datos financieros. Las pruebas usan una versión simulada.
abstract interface class AuthService {
  /// Sesión actual: emite enseguida la que haya (o `null`) y luego cada
  /// cambio.
  Stream<AccountUser?> sessionChanges();

  /// Elige la cuenta de Google y entra a Firebase. Lanza [AuthException].
  Future<AccountUser> signInWithGoogle();

  /// Cierra la sesión en Firebase y en el selector de cuentas de Google.
  Future<void> signOut();
}

/// Firebase Authentication con la cuenta de Google del teléfono (Credential
/// Manager en Android).
///
/// - La sesión la guarda y renueva Firebase (token de actualización en el
///   almacenamiento privado de la app; el token de acceso caduca en una hora
///   y se renueva solo). La app nunca guarda ni registra tokens.
/// - Firebase se inicia la primera vez que se necesita, no al abrir la app.
/// - Sin `google-services.json` (repositorio público, D56) Firebase no se
///   puede iniciar: la sesión queda vacía y entrar con Google avisa que no
///   está disponible.
final class FirebaseAuthService implements AuthService {
  FirebaseAuthService();

  Future<FirebaseAuth?>? _auth;
  Future<void>? _googleReady;

  Future<FirebaseAuth?> _firebase() => _auth ??= () async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      return FirebaseAuth.instance;
    } on Object {
      return null;
    }
  }();

  Future<void> _google() => _googleReady ??= GoogleSignIn.instance.initialize();

  @override
  Stream<AccountUser?> sessionChanges() async* {
    final auth = await _firebase();
    if (auth == null) {
      yield null;
      return;
    }
    yield* auth.authStateChanges().map(_toUser);
  }

  @override
  Future<AccountUser> signInWithGoogle() async {
    final auth = await _firebase();
    if (auth == null) throw const AuthException(AuthErrorKind.notConfigured);
    try {
      await _google();
      final google = GoogleSignIn.instance;
      if (!google.supportsAuthenticate()) {
        throw const AuthException(AuthErrorKind.notConfigured);
      }
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) throw const AuthException(AuthErrorKind.unknown);
      final result = await auth.signInWithCredential(
        GoogleAuthProvider.credential(idToken: idToken),
      );
      final user = result.user;
      if (user == null) throw const AuthException(AuthErrorKind.unknown);
      return _toUser(user)!;
    } on GoogleSignInException catch (e) {
      throw AuthException(switch (e.code) {
        GoogleSignInExceptionCode.canceled ||
        GoogleSignInExceptionCode.interrupted => AuthErrorKind.cancelled,
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          AuthErrorKind.notConfigured,
        _ => AuthErrorKind.unknown,
      });
    } on FirebaseAuthException catch (e) {
      throw AuthException(switch (e.code) {
        'network-request-failed' => AuthErrorKind.network,
        'user-disabled' => AuthErrorKind.accountDisabled,
        'operation-not-allowed' => AuthErrorKind.notConfigured,
        _ => AuthErrorKind.unknown,
      });
    } on FirebaseException catch (e) {
      throw AuthException(
        e.code == 'network-request-failed'
            ? AuthErrorKind.network
            : AuthErrorKind.unknown,
      );
    }
  }

  @override
  Future<void> signOut() async {
    final auth = await _firebase();
    // Primero Firebase: aunque Google falle, la sesión de Hoymoni se cierra.
    await auth?.signOut();
    try {
      await _google();
      await GoogleSignIn.instance.signOut();
    } on Object {
      // Solo limpia la cuenta recordada por el selector; no es crítico.
    }
  }

  static AccountUser? _toUser(User? user) => user == null
      ? null
      : AccountUser(
          uid: user.uid,
          displayName: user.displayName,
          email: user.email,
          photoUrl: user.photoURL,
        );
}

/// Cómo eligió entrar la persona en este teléfono. Va en el almacenamiento
/// seguro, como el PIN: es de este teléfono y no viaja en las copias.
final class AccountRepository {
  const AccountRepository(this._store);

  final SecureStore _store;

  static const key = 'account_mode';

  Future<AccountMode> loadMode() async =>
      AccountMode.byName(await _store.read(key));

  Future<void> saveMode(AccountMode mode) => mode == AccountMode.undecided
      ? _store.delete(key)
      : _store.write(key, mode.name);
}

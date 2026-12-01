import 'dart:async';

import 'package:finanzas_app/data/account/auth_service.dart';
import 'package:finanzas_app/domain/account/account.dart';

/// Cuenta de Google de prueba (no es real).
const testGoogleUser = AccountUser(
  uid: 'uid-prueba',
  displayName: 'Ana María Prueba',
  email: 'ana.prueba@example.com',
);

/// Inicio de sesión simulado: sin red ni Google. [session] es la sesión que
/// Firebase tendría guardada en el teléfono; [failWith] hace fallar el
/// siguiente intento con ese error.
final class FakeAuthService implements AuthService {
  FakeAuthService({this.session, this.nextUser = testGoogleUser});

  AccountUser? session;
  AccountUser nextUser;
  AuthErrorKind? failWith;
  int signIns = 0;
  int signOuts = 0;

  /// Cuentas eliminadas (uid).
  final deleted = <String>[];

  final _changes = StreamController<AccountUser?>.broadcast();

  @override
  Stream<AccountUser?> sessionChanges() async* {
    yield session;
    yield* _changes.stream;
  }

  @override
  Future<AccountUser> signInWithGoogle() async {
    signIns++;
    final error = failWith;
    if (error != null) throw AuthException(error);
    session = nextUser;
    _changes.add(session);
    return nextUser;
  }

  @override
  Future<void> signOut() async {
    signOuts++;
    session = null;
    _changes.add(null);
  }

  @override
  Future<void> deleteAccount() async {
    final error = failWith;
    if (error != null) throw AuthException(error);
    final user = session ?? nextUser;
    deleted.add(user.uid);
    await signOut();
  }

  /// Google revocó la sesión (p. ej. desde otro dispositivo).
  void revoke() {
    session = null;
    _changes.add(null);
  }
}

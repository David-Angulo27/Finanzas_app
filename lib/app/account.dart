import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/account/auth_service.dart';
import '../domain/account/account.dart';
import 'di.dart';
import 'privacy.dart';

final authServiceProvider = Provider<AuthService>(
  (ref) => FirebaseAuthService(),
);

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => AccountRepository(ref.watch(secureStoreProvider)),
);

final accountProvider = NotifierProvider<AccountController, AccountState>(
  AccountController.new,
);

final class AccountState {
  const AccountState({
    this.loaded = false,
    this.mode = AccountMode.undecided,
    this.sessionKnown = false,
    this.user,
  });

  /// Ya se leyó cómo eligió entrar (hasta entonces no se decide la
  /// pantalla).
  final bool loaded;
  final AccountMode mode;

  /// Firebase ya informó la sesión guardada.
  final bool sessionKnown;
  final AccountUser? user;

  bool get needsWelcome =>
      loaded &&
      AccountRules.needsWelcome(
        mode: mode,
        sessionKnown: sessionKnown,
        user: user,
      );
}

/// Cuenta de Hoymoni (D56): entrar con Google, sin cuenta, o cerrar sesión.
/// Cerrar sesión vuelve a la bienvenida y **no** borra los datos del
/// teléfono.
final class AccountController extends Notifier<AccountState> {
  StreamSubscription<AccountUser?>? _session;

  AuthService get _auth => ref.read(authServiceProvider);
  AccountRepository get _repo => ref.read(accountRepositoryProvider);

  @override
  AccountState build() {
    ref.onDispose(() => _session?.cancel());
    unawaited(_load());
    return const AccountState();
  }

  Future<void> _load() async {
    AccountMode mode;
    try {
      mode = await _repo.loadMode();
    } on Object {
      // Almacén ilegible (D46): se vuelve a preguntar; los datos no se tocan.
      mode = AccountMode.undecided;
    }
    if (!ref.mounted) return;
    state = AccountState(loaded: true, mode: mode);
    // Quien entra sin cuenta nunca inicia Firebase.
    if (mode == AccountMode.google) _watchSession();
  }

  void _watchSession() {
    _session ??= _auth.sessionChanges().listen(
      (user) => state = AccountState(
        loaded: true,
        mode: state.mode,
        sessionKnown: true,
        user: user,
      ),
      onError: (Object _) => state = AccountState(
        loaded: true,
        mode: state.mode,
        sessionKnown: true,
      ),
    );
  }

  /// Entra con Google. Lanza [AuthException] (la pantalla muestra el
  /// mensaje); si falla, nada cambia.
  Future<void> signInWithGoogle() async {
    // La ventana de cuentas de Google es del sistema: al volver no se pide
    // el PIN.
    final user = await ref
        .read(externalActivityProvider)
        .run(_auth.signInWithGoogle);
    await _repo.saveMode(AccountMode.google);
    state = AccountState(
      loaded: true,
      mode: AccountMode.google,
      sessionKnown: true,
      user: user,
    );
    _watchSession();
  }

  Future<void> continueWithoutAccount() async {
    await _repo.saveMode(AccountMode.local);
    state = const AccountState(loaded: true, mode: AccountMode.local);
  }

  /// Cierra la sesión y vuelve a la bienvenida. Los datos se quedan.
  Future<void> signOut() async {
    await _auth.signOut();
    await _repo.saveMode(AccountMode.undecided);
    state = const AccountState(loaded: true, sessionKnown: true);
    await ref.read(privacyProvider.notifier).forget();
  }
}

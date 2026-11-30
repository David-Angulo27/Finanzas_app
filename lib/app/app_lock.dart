import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/security/security.dart';
import 'di.dart';

enum LockStatus {
  /// Leyendo los ajustes: no se muestra nada todavía.
  loading,
  locked,
  unlocked,
}

final class AppLockState {
  const AppLockState({
    required this.status,
    this.settings = const SecuritySettings(),
    this.lockout = LockoutState.none,
    this.biometricsAvailable = false,
  });

  static const loading = AppLockState(status: LockStatus.loading);

  final LockStatus status;
  final SecuritySettings settings;
  final LockoutState lockout;

  /// Huella o rostro activados en la app y disponibles en el teléfono.
  final bool biometricsAvailable;

  AppLockState copyWith({
    LockStatus? status,
    SecuritySettings? settings,
    LockoutState? lockout,
    bool? biometricsAvailable,
  }) => AppLockState(
    status: status ?? this.status,
    settings: settings ?? this.settings,
    lockout: lockout ?? this.lockout,
    biometricsAvailable: biometricsAvailable ?? this.biometricsAvailable,
  );
}

/// Resultado de un intento de PIN.
sealed class PinAttempt {
  const PinAttempt();
}

final class PinAccepted extends PinAttempt {
  const PinAccepted();
}

final class PinRejected extends PinAttempt {
  const PinRejected(this.attemptsBeforeWait);

  /// Intentos que quedan antes de tener que esperar.
  final int attemptsBeforeWait;
}

final class PinMustWait extends PinAttempt {
  const PinMustWait(this.remaining);

  final Duration remaining;
}

final appLockProvider = NotifierProvider<AppLockController, AppLockState>(
  AppLockController.new,
);

/// Bloqueo de la app (D46): al abrirla y al volver a ella (según el ajuste)
/// pide el PIN o la huella. El estado vive en memoria; los ajustes y los
/// intentos fallidos, en el almacenamiento seguro.
final class AppLockController extends Notifier<AppLockState> {
  DateTime? _leftAt;

  @override
  AppLockState build() {
    unawaited(_load(lockIfEnabled: true));
    return AppLockState.loading;
  }

  DateTime get _now => ref.read(clockProvider).now();

  Future<void> _load({required bool lockIfEnabled}) async {
    final repo = ref.read(securityRepositoryProvider);
    final SecuritySettings settings;
    final LockoutState lockout;
    try {
      settings = await repo.load();
      lockout = await repo.loadLockout();
    } on Object {
      // Almacenamiento seguro ilegible: sin PIN no hay con qué comparar, así
      // que no se bloquea (dejar a la persona fuera de sus datos sería peor;
      // Android ya borra el almacén si pierde la clave). Ver D46.
      if (ref.mounted) {
        state = const AppLockState(status: LockStatus.unlocked);
      }
      return;
    }
    final biometrics =
        settings.biometricsEnabled &&
        await ref.read(biometricAuthProvider).isAvailable();
    await ref
        .read(windowPrivacyProvider)
        .setHidden(hidden: settings.hideContent);
    if (!ref.mounted) return;
    final status = !settings.pinEnabled
        ? LockStatus.unlocked
        : lockIfEnabled
        ? LockStatus.locked
        : state.status == LockStatus.loading
        ? LockStatus.unlocked
        : state.status;
    state = AppLockState(
      status: status,
      settings: settings,
      lockout: lockout,
      biometricsAvailable: biometrics,
    );
  }

  /// Vuelve a leer los ajustes tras cambiarlos (sin bloquear).
  Future<void> reload() => _load(lockIfEnabled: false);

  /// La app pasó a segundo plano.
  void appLeft() {
    if (ref.read(externalActivityProvider).isActiveOrRecent) return;
    _leftAt ??= _now;
  }

  /// La app volvió al primer plano.
  void appReturned() {
    final leftAt = _leftAt;
    _leftAt = null;
    if (leftAt == null ||
        state.status != LockStatus.unlocked ||
        !state.settings.pinEnabled ||
        ref.read(externalActivityProvider).isActiveOrRecent) {
      return;
    }
    if (PinRules.shouldLockOnReturn(
      leftAt: leftAt,
      now: _now,
      autoLock: state.settings.autoLock,
    )) {
      state = state.copyWith(status: LockStatus.locked);
    }
  }

  void lockNow() {
    if (state.settings.pinEnabled) {
      state = state.copyWith(status: LockStatus.locked);
    }
  }

  /// Comprueba el PIN (respetando la espera tras varios fallos).
  Future<PinAttempt> submitPin(String pin) async {
    final repo = ref.read(securityRepositoryProvider);
    final remaining = state.lockout.remaining(_now);
    if (remaining > Duration.zero) return PinMustWait(remaining);
    if (await repo.verifyPin(pin)) {
      await repo.saveLockout(LockoutState.none);
      state = state.copyWith(
        status: LockStatus.unlocked,
        lockout: LockoutState.none,
      );
      return const PinAccepted();
    }
    final lockout = PinRules.registerFailure(state.lockout, _now);
    await repo.saveLockout(lockout);
    state = state.copyWith(lockout: lockout);
    final wait = lockout.remaining(_now);
    return wait > Duration.zero
        ? PinMustWait(wait)
        : PinRejected(PinRules.attemptsBeforeWait(lockout));
  }

  /// Pide huella o rostro. Sirve aunque el PIN esté en espera por intentos
  /// fallidos (Android limita sus propios intentos) y reinicia esa cuenta.
  Future<bool> unlockWithBiometrics() async {
    if (!state.biometricsAvailable) return false;
    final ok = await ref
        .read(externalActivityProvider)
        .run(
          () => ref
              .read(biometricAuthProvider)
              .authenticate('Desbloquea Finanzas para ver tus datos'),
        );
    if (ok && ref.mounted) {
      await ref.read(securityRepositoryProvider).saveLockout(LockoutState.none);
      state = state.copyWith(
        status: LockStatus.unlocked,
        lockout: LockoutState.none,
      );
    }
    return ok;
  }
}

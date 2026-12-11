import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/privacy/privacy_consent_repository.dart';
import '../domain/privacy/privacy_policy.dart';
import 'di.dart';

final privacyConsentRepositoryProvider = Provider<PrivacyConsentRepository>(
  (ref) => PrivacyConsentRepository(ref.watch(secureStoreProvider)),
);

/// Si el usuario aceptó la política de privacidad vigente (D73).
final privacyProvider = NotifierProvider<PrivacyController, PrivacyState>(
  PrivacyController.new,
);

/// La casilla del registro: siempre empieza sin marcar.
final privacyTickProvider = NotifierProvider<PrivacyTick, bool>(
  PrivacyTick.new,
);

final class PrivacyState {
  const PrivacyState({this.loaded = false, this.consent});

  /// Ya se leyó lo guardado (hasta entonces no se decide la pantalla).
  final bool loaded;
  final PrivacyConsent? consent;

  bool get accepted => consent?.isCurrent ?? false;
}

final class PrivacyController extends Notifier<PrivacyState> {
  PrivacyConsentRepository get _repo =>
      ref.read(privacyConsentRepositoryProvider);

  @override
  PrivacyState build() {
    unawaited(_load());
    return const PrivacyState();
  }

  Future<void> _load() async {
    PrivacyConsent? consent;
    try {
      consent = await _repo.load();
    } on Object {
      // Almacén ilegible (D46): se vuelve a preguntar.
    }
    if (ref.mounted && !state.loaded) {
      state = PrivacyState(loaded: true, consent: consent);
    }
  }

  Future<void> accept() async {
    final consent = PrivacyConsent(
      version: PrivacyPolicy.version,
      acceptedAt: ref.read(clockProvider).now(),
    );
    await _repo.save(consent);
    state = PrivacyState(loaded: true, consent: consent);
  }

  /// Al cerrar sesión: quien entre después debe aceptarla.
  Future<void> forget() async {
    await _repo.clear();
    ref.read(privacyTickProvider.notifier).set(ticked: false);
    state = const PrivacyState(loaded: true);
  }
}

final class PrivacyTick extends Notifier<bool> {
  @override
  bool build() => false;

  void set({required bool ticked}) => state = ticked;
}

import '../../domain/privacy/privacy_policy.dart';
import '../security/secure_store.dart';

/// La política que aceptó el usuario en este teléfono (D73). Va en el
/// almacenamiento seguro: no viaja en las copias y se borra con los datos.
final class PrivacyConsentRepository {
  const PrivacyConsentRepository(this._store);

  final SecureStore _store;

  static const versionKey = 'privacy_version';
  static const dateKey = 'privacy_accepted_at';

  Future<PrivacyConsent?> load() async {
    final version = await _store.read(versionKey);
    final date = DateTime.tryParse(await _store.read(dateKey) ?? '');
    if (version == null || date == null) return null;
    return PrivacyConsent(version: version, acceptedAt: date.toLocal());
  }

  Future<void> save(PrivacyConsent consent) async {
    // La versión al final: sin ella no cuenta como aceptada.
    await _store.write(dateKey, consent.acceptedAt.toUtc().toIso8601String());
    await _store.write(versionKey, consent.version);
  }

  Future<void> clear() async {
    await _store.delete(versionKey);
    await _store.delete(dateKey);
  }
}

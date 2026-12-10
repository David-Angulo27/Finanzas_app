import 'merchant_catalog.dart';

/// Ajustes de la captura automática.
final class CapturePreferences {
  const CapturePreferences({
    this.isEnabled = false,
    this.smsEnabled = true,
    this.walletEnabled = true,
    this.inboxFirstSeenAt,
    this.inboxOpenedAt,
    this.introSeenAt,
  });

  final bool isEnabled;
  final bool smsEnabled;
  final bool walletEnabled;

  /// Cuándo se mostró la bandeja por primera vez y cuándo se abrió.
  final DateTime? inboxFirstSeenAt;
  final DateTime? inboxOpenedAt;
  final DateTime? introSeenAt;

  static const newLabelDuration = Duration(days: 7);

  /// Etiqueta "Nuevo": 7 días, o hasta que abra la bandeja.
  bool showsNewLabel(DateTime now) {
    if (inboxOpenedAt != null) return false;
    final first = inboxFirstSeenAt;
    return first == null || now.difference(first) < newLabelDuration;
  }
}

abstract interface class CaptureSettingsRepository {
  Stream<CapturePreferences> watchPreferences();

  /// La bandeja se vio en Inicio. Solo cuenta la primera vez.
  Future<void> markInboxSeen(DateTime now);

  /// La bandeja se abrió. Solo cuenta la primera vez.
  Future<void> markInboxOpened(DateTime now);

  Stream<List<MerchantRule>> watchMerchantRules();

  /// Crea la regla del comercio o reemplaza la que tenía.
  Future<void> saveMerchantRule(MerchantRule rule);

  Future<void> deleteMerchantRule(String merchantKey);
}

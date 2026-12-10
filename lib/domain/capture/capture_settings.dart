import 'capture.dart';
import 'generic_extractor.dart';
import 'merchant_catalog.dart';
import 'parser_template.dart';
import 'recurring_matcher.dart';

/// Apps que se escuchan. Ninguna otra: ni siquiera se mira su contenido.
abstract final class ListenedApps {
  static const wallet = 'com.google.android.apps.walletnfcrel';

  /// La app de mensajes predeterminada del teléfono, sea cual sea.
  static const phoneDefault = 'default';

  /// Las de mensajes que vienen de fábrica.
  static const smsNames = {
    phoneDefault: 'La app de mensajes del teléfono',
    'com.google.android.apps.messaging': 'Mensajes de Google',
    'com.samsung.android.messaging': 'Mensajes de Samsung',
  };

  static final _id = RegExp(r'^[A-Za-z]\w*(?:\.[A-Za-z]\w*)+$');

  /// ¿Parece el nombre interno de una app?
  static bool isValid(String id) => id.length <= 120 && _id.hasMatch(id);
}

/// Ajustes de la captura automática.
final class CapturePreferences {
  const CapturePreferences({
    this.isEnabled = false,
    this.smsEnabled = true,
    this.walletEnabled = true,
    this.smsApps = const {},
    this.directSms = false,
    this.tolerance = const RecurringTolerance(),
    this.inboxFirstSeenAt,
    this.inboxOpenedAt,
    this.introSeenAt,
  });

  final bool isEnabled;
  final bool smsEnabled;
  final bool walletEnabled;

  /// Apps de mensajes elegidas (ver [ListenedApps]).
  final Set<String> smsApps;

  /// Leer los SMS directamente (solo en compilaciones que lo permiten).
  final bool directSms;

  /// Para reconocer los pagos recurrentes.
  final RecurringTolerance tolerance;

  /// Cuándo se mostró la bandeja por primera vez y cuándo se abrió.
  final DateTime? inboxFirstSeenAt;
  final DateTime? inboxOpenedAt;

  /// Cuándo se presentó la captura (en el recorrido o como novedad).
  final DateTime? introSeenAt;

  /// Qué apps debe escuchar el teléfono.
  Set<String> get listenedWallet =>
      isEnabled && walletEnabled ? const {ListenedApps.wallet} : const {};
  Set<String> get listenedSms => isEnabled && smsEnabled ? smsApps : const {};
  bool get readsSms => isEnabled && smsEnabled && directSms;

  /// ¿Se aceptan mensajes de esa fuente? Lo pegado a mano, siempre.
  bool accepts(CaptureSource source) => switch (source) {
    CaptureSource.manual => true,
    CaptureSource.sms => isEnabled && smsEnabled,
    CaptureSource.googleWallet => isEnabled && walletEnabled,
  };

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

  Future<void> setEnabled({required bool enabled});

  Future<void> setSmsEnabled({required bool enabled});

  Future<void> setWalletEnabled({required bool enabled});

  Future<void> setSmsApps(Set<String> apps);

  Future<void> setDirectSms({required bool enabled});

  /// La bandeja se vio en Inicio. Solo cuenta la primera vez.
  Future<void> markInboxSeen(DateTime now);

  /// La bandeja se abrió. Solo cuenta la primera vez.
  Future<void> markInboxOpened(DateTime now);

  /// La captura ya se presentó. Solo cuenta la primera vez.
  Future<void> markIntroSeen(DateTime now);

  Stream<List<MerchantRule>> watchMerchantRules();

  /// Crea la regla del comercio o reemplaza la que tenía.
  Future<void> saveMerchantRule(MerchantRule rule);

  Future<void> deleteMerchantRule(String merchantKey);

  /// Palabras clave propias, o de la app pero apagadas.
  Stream<List<CaptureKeyword>> watchKeywords();

  /// Agrega una palabra o reemplaza la que había igual.
  Future<void> saveKeyword(CaptureKeyword keyword);

  Future<void> deleteKeyword(String word);

  /// Los formatos enseñados (del más nuevo al más viejo) y los descargados.
  Stream<List<ParserTemplate>> watchTemplates();

  Future<void> saveLearnedTemplate(ParserTemplate template);

  Future<void> deleteLearnedTemplate(String id);

  /// Cambia todos los descargados por [templates], todo o nada.
  Future<void> replaceDownloaded(List<ParserTemplate> templates);

  /// Cuándo se descargaron por última vez.
  Future<DateTime?> downloadedAt();

  Future<void> setTolerance(RecurringTolerance tolerance);

  /// Otros nombres con los que llega el cobro de cada recurrente, en su forma
  /// para comparar.
  Stream<Map<String, Set<String>>> watchRecurringAliases();

  Future<void> saveRecurringAlias(String ruleId, String alias);

  Future<void> deleteRecurringAlias(String ruleId, String alias);
}

import 'capture.dart';
import 'generic_extractor.dart';
import 'merchant_catalog.dart';
import 'parser_template.dart';
import 'recurring_matcher.dart';

/// Apps cuyos avisos se pueden leer: Google Wallet y las de bancos que elija el
/// usuario. Nunca una de mensajes: los SMS se leen con su propio permiso (D76).
abstract final class ListenedApps {
  static const wallet = 'com.google.android.apps.walletnfcrel';

  /// Bancos y billeteras de Colombia, por el nombre interno de su app en
  /// Google Play.
  static const banks = {
    'com.nequi.MobileApp': 'Nequi',
    'co.com.bancolombia.personas.superapp': 'Bancolombia',
    'com.davivienda.daviplataapp': 'DaviPlata',
    'com.davivienda.daviviendaapp': 'Davivienda',
    'co.com.bbva.mb': 'BBVA',
    'com.bancodebogota.bancamovil': 'Banco de Bogotá',
    'com.grupoavaloc1.bancamovil': 'Banco de Occidente',
    'com.grupoavalav1.bancamovil': 'AV Villas',
    'com.grupoavalpo.bancamovil': 'Banco Popular',
    'com.bcs.retail': 'Banco Caja Social',
    'co.com.bancofalabella.mobile.omc': 'Banco Falabella',
    'com.nu.production': 'Nu',
    'co.com.lulobank.production': 'Lulo',
    'com.avalsolucionesdigitalessa.dale_app_embedded': 'dale!',
    'com.movilred.subscriber': 'MOVii',
    'com.mercadopago.wallet': 'Mercado Pago',
    'com.global66.cards': 'Global66',
  };

  /// Apps de mensajes conocidas. El teléfono dice además cuáles suyas manejan
  /// SMS (`CaptureBridge.messagingApps`).
  static const _messaging = {
    'default',
    'com.google.android.apps.messaging',
    'com.samsung.android.messaging',
    'com.android.mms',
    'com.android.messaging',
    'com.huawei.message',
    'com.oneplus.mms',
    'com.motorola.messaging',
    'com.sonyericsson.conversations',
    'com.truecaller',
    'com.textra',
    'com.p1.chompsms',
    'com.handcent.app.nextsms',
    'com.jb.gosms',
    'xyz.klinker.messenger',
    'com.microsoft.android.smsorganizer',
    'org.thoughtcrime.securesms',
    'org.telegram.messenger',
    'com.whatsapp',
    'com.whatsapp.w4b',
    'com.facebook.orca',
    'com.facebook.mlite',
  };

  static final _id = RegExp(r'^[A-Za-z]\w*(?:\.[A-Za-z]\w*)+$');

  /// ¿Parece el nombre interno de una app?
  static bool isValid(String id) => id.length <= 120 && _id.hasMatch(id);

  static bool isMessaging(String id) => _messaging.contains(id);
}

/// Ajustes de la captura automática.
final class CapturePreferences {
  const CapturePreferences({
    this.isEnabled = false,
    this.smsEnabled = false,
    this.walletEnabled = true,
    this.bankApps = const {},
    this.smsInvitePending = false,
    this.tolerance = const RecurringTolerance(),
    this.inboxFirstSeenAt,
    this.inboxOpenedAt,
    this.introSeenAt,
    this.homeIntroShows = 0,
  });

  final bool isEnabled;

  /// El usuario aceptó que se lean los SMS de su banco al llegar.
  final bool smsEnabled;
  final bool walletEnabled;

  /// Apps de bancos elegidas (ver [ListenedApps.banks]).
  final Set<String> bankApps;

  /// Antes detectaba los SMS por sus notificaciones: falta invitarlo, una sola
  /// vez, a activar el permiso de SMS.
  final bool smsInvitePending;

  /// Para reconocer los pagos recurrentes.
  final RecurringTolerance tolerance;

  /// Cuándo se mostró la bandeja por primera vez y cuándo se abrió.
  final DateTime? inboxFirstSeenAt;
  final DateTime? inboxOpenedAt;

  /// Cuándo se presentó la captura (en el recorrido o como novedad).
  final DateTime? introSeenAt;

  /// Cuántas veces el avatar presentó "Movimientos detectados" en Inicio
  /// (D97). Al tocarlo o cerrarlo queda en [homeIntroLimit].
  final int homeIntroShows;

  /// Cuántas veces sale como máximo, para no cansar.
  static const homeIntroLimit = 3;

  /// Ya abrió la bandeja: no hace falta presentársela.
  bool get knowsInbox => inboxOpenedAt != null;

  /// ¿Debe presentarse otra vez?
  bool get showsHomeIntro => !knowsInbox && homeIntroShows < homeIntroLimit;

  /// Qué apps debe escuchar el teléfono.
  Set<String> get listenedWallet =>
      isEnabled && walletEnabled ? const {ListenedApps.wallet} : const {};
  Set<String> get listenedBanks => isEnabled ? bankApps : const {};

  /// Si hace falta el acceso a notificaciones, y el permiso de SMS.
  bool get readsNotifications =>
      listenedWallet.isNotEmpty || listenedBanks.isNotEmpty;
  bool get readsSms => isEnabled && smsEnabled;

  /// ¿Se aceptan mensajes de esa fuente? Lo pegado a mano, siempre.
  bool accepts(CaptureSource source) => switch (source) {
    CaptureSource.manual => true,
    CaptureSource.sms => readsSms,
    CaptureSource.googleWallet => isEnabled && walletEnabled,
    CaptureSource.bankApp => isEnabled && bankApps.isNotEmpty,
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

  /// Lanza `DomainException` si alguna es una app de mensajes.
  Future<void> setBankApps(Set<String> apps);

  /// Ya se le mostró la invitación a activar los SMS.
  Future<void> markSmsInviteSeen();

  /// La bandeja se vio en Inicio. Solo cuenta la primera vez.
  Future<void> markInboxSeen(DateTime now);

  /// El avatar presentó "Movimientos detectados" en Inicio una vez más
  /// (D97); nunca pasa de [CapturePreferences.homeIntroLimit].
  Future<void> countHomeIntro();

  /// Lo tocó o lo cerró: no vuelve a salir.
  Future<void> finishHomeIntro();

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

import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../ledger/transaction.dart';

/// Por dónde llegó un movimiento. Se guarda por nombre.
enum CaptureSource {
  sms('SMS'),
  googleWallet('Google Wallet'),

  /// Un aviso de la app de un banco que eligió el usuario.
  bankApp('App del banco'),
  manual('Manual');

  const CaptureSource(this.label);

  /// Siempre texto, nunca el logo de un tercero.
  final String label;
}

/// Qué parece ser el movimiento.
enum DetectedType {
  expense('Gasto'),
  income('Ingreso'),

  /// Retiro o avance: el dinero pasa a efectivo, no se gasta.
  withdrawal('Retiro'),

  /// Pago de una tarjeta de crédito: paga una deuda, no es un gasto.
  cardPayment('Pago de tarjeta');

  const DetectedType(this.label);

  final String label;
}

/// De menor a mayor: se comparan por posición.
enum CaptureConfidence {
  low('Baja'),
  medium('Media'),
  high('Alta');

  const CaptureConfidence(this.label);

  final String label;
}

/// Capa del lector que resolvió el mensaje.
enum ExtractionLayer { template, generic, deviceAi, learned }

/// `pendiente`, `confirmado`, `descartado` y `vinculado a recurrente`.
enum DetectedStatus { pending, confirmed, discarded, linkedToRecurring }

/// Mensaje tal como llegó. Vive solo en memoria mientras se lee: su texto
/// **nunca** se guarda, se registra ni sale del teléfono.
final class RawCapture {
  const RawCapture({
    required this.source,
    required this.text,
    required this.receivedAt,
    this.alsoReceivedAt,
    this.sender,
  });

  final CaptureSource source;

  /// En Google Wallet: el título y el texto de la notificación, en dos líneas.
  final String text;
  final DateTime receivedAt;

  /// La otra hora de un SMS ya guardado en el teléfono: cuándo lo envió el
  /// banco y cuándo llegó. Al importarlos, así se reconoce el que ya se había
  /// detectado con cualquiera de las dos.
  final DateTime? alsoReceivedAt;

  /// Remitente del SMS (código corto o nombre), si se conoce.
  final String? sender;

  /// Sin el texto, para que nunca termine en un registro por descuido.
  @override
  String toString() => 'RawCapture(${source.name}, $receivedAt)';
}

/// De dónde salen los mensajes: SMS, notificaciones o pegado a mano. Todas
/// entregan [RawCapture] al mismo lector y terminan en la misma bandeja.
///
/// Una fuente futura (por ejemplo, finanzas abiertas de los bancos) solo
/// tiene que implementar esto; ver `docs/CAPTURA.md`.
abstract interface class TransactionSource {
  Set<CaptureSource> get provides;

  /// Los mensajes que esperan, una sola vez cada uno.
  Future<List<RawCapture>> take();
}

/// Lo que el lector entendió de un mensaje. No afecta ningún saldo.
final class ExtractedTransaction {
  const ExtractedTransaction({
    required this.source,
    required this.type,
    required this.occurredAt,
    required this.receivedAt,
    required this.confidence,
    required this.layer,
    required this.fingerprint,
    this.alsoReceivedAt,
    this.amount,
    this.merchant,
    this.merchantKey,
    this.last4,
    this.templateId,
    this.maskedSnippet,
  });

  final CaptureSource source;
  final DetectedType type;

  /// `null` si no se pudo leer: hay que completarlo a mano.
  final Money? amount;

  /// Comercio o destino como venía en el mensaje, y su forma para comparar.
  final String? merchant;
  final String? merchantKey;

  /// Últimos 4 dígitos de la tarjeta o cuenta.
  final String? last4;
  final DateTime occurredAt;
  final DateTime receivedAt;

  /// Ver [RawCapture.alsoReceivedAt].
  final DateTime? alsoReceivedAt;
  final CaptureConfidence confidence;
  final ExtractionLayer layer;
  final String? templateId;

  /// Para reconocer el mismo pago si llega por dos fuentes.
  final String fingerprint;

  /// Fragmento sin números largos, saldos ni códigos. Solo cuando no se leyó
  /// bien, para poder enseñarle el formato a la app.
  final String? maskedSnippet;
}

/// Movimiento en la bandeja. Solo al confirmarlo se registra en la app.
final class DetectedTransaction {
  const DetectedTransaction({
    required this.id,
    required this.sources,
    required this.type,
    required this.currencyCode,
    required this.occurredAt,
    required this.receivedAt,
    required this.confidence,
    required this.layer,
    required this.status,
    required this.fingerprint,
    this.amount,
    this.merchant,
    this.merchantKey,
    this.last4,
    this.recurringRuleId,
    this.recurringOccurrence,
    this.dismissedRuleIds = const {},
    this.duplicateDismissed = false,
    this.transactionId,
    this.maskedSnippet,
    this.resolvedAt,
  });

  final String id;

  /// Más de una si el mismo pago llegó por varias.
  final Set<CaptureSource> sources;
  final DetectedType type;
  final Money? amount;
  final String currencyCode;
  final String? merchant;
  final String? merchantKey;
  final String? last4;
  final DateTime occurredAt;
  final DateTime receivedAt;
  final CaptureConfidence confidence;
  final ExtractionLayer layer;
  final DetectedStatus status;
  final String fingerprint;

  /// Recurrente con el que se vinculó al confirmarlo.
  final String? recurringRuleId;
  final LocalDate? recurringOccurrence;

  /// Recurrentes que el usuario dijo que NO eran: no se vuelven a sugerir.
  final Set<String> dismissedRuleIds;

  /// El usuario dijo que no es un movimiento que ya había registrado.
  final bool duplicateDismissed;

  /// Movimiento que se registró al confirmarlo.
  final String? transactionId;
  final String? maskedSnippet;

  /// Cuándo se confirmó o descartó.
  final DateTime? resolvedAt;

  bool get isPending => status == DetectedStatus.pending;
}

/// Qué pasó con un movimiento leído: si ya estaba (el mismo pago por otra
/// fuente), `isNew` es falso e `id` es el que ya había.
typedef AddedCapture = ({String id, bool isNew});

/// Cuánto se guarda un movimiento descartado antes de borrarse.
const discardedRetention = Duration(days: 30);

typedef ImprovedReading = ({
  DetectedType type,
  Money? amount,
  String? merchant,
  String? last4,
  ExtractionLayer layer,
  String? templateId,
});

abstract interface class DetectedRepository {
  /// Pendientes, del más reciente al más antiguo.
  Stream<List<DetectedTransaction>> watchPending();

  /// Descartados que aún se pueden restaurar.
  Stream<List<DetectedTransaction>> watchDiscarded();

  /// Deja [extracted] en la bandeja, o lo une al que ya había si es el mismo
  /// pago (`CaptureDedupe`). No registra ningún gasto. Al importar varios,
  /// [matched] son los que ya encontró o dejó esa misma importación.
  Future<AddedCapture> add(
    ExtractedTransaction extracted, {
    Set<String> matched = const {},
  });

  /// Registra [draft] y saca el movimiento de la bandeja, todo o nada. Es lo
  /// único que afecta un saldo. Devuelve la operación registrada.
  Future<String> confirm(String id, TransactionDraft draft, DateTime now);

  /// "Sí, es el mismo": registra **un solo** movimiento, que es el pago del
  /// recurrente [ruleId] para [occurrence], y lo saca de las dos bandejas.
  /// Todo o nada. [accountId] y [debitCardId], si no se pagó con la cuenta de
  /// siempre.
  Future<String> linkToRecurring(
    String id, {
    required String ruleId,
    required LocalDate occurrence,
    required Money amount,
    required LocalDate date,
    required DateTime now,
    String? accountId,
    String? debitCardId,
  });

  /// "No, es otro": no se vuelven a sugerir esos recurrentes.
  Future<void> dismissRecurring(String id, Set<String> ruleIds);

  /// Confirma varios: si uno falla, no se registra ninguno.
  Future<void> confirmAll(Map<String, TransactionDraft> drafts, DateTime now);

  Future<void> discard(String id, DateTime now);

  /// Completa un pendiente con lo que se aprendió de él: por la IA del teléfono
  /// o porque el usuario enseñó su formato. Lo que [reading] no trae se deja
  /// como estaba.
  Future<void> improve(String id, ImprovedReading reading);

  /// Cuántos mensajes resolvió cada capa. Solo para revisar el lector.
  Future<Map<ExtractionLayer, int>> countByLayer();

  /// "Es otro": no es el movimiento que el usuario ya había registrado.
  Future<void> dismissDuplicate(String id);

  /// Operaciones que nacieron de un movimiento detectado.
  Stream<Set<String>> watchRecordedIds();

  Future<void> restore(String id);

  /// Borra los descartados hace más de [discardedRetention].
  Future<int> purgeDiscarded(DateTime now);

  /// La bandeja cambió por detrás (se leyó un mensaje con la app cerrada):
  /// hay que volver a consultarla.
  void refresh();

  /// "Borrar todos los movimientos detectados no confirmados".
  Future<int> deleteUnconfirmed();
}

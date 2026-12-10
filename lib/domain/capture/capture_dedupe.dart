import '../../core/local_date.dart';
import '../ledger/transaction.dart';
import 'capture.dart';
import 'merchant_names.dart';

/// Reconoce cuándo dos avisos hablan del mismo pago, y cuándo un pago
/// detectado parece estar ya registrado a mano.
abstract final class CaptureDedupe {
  /// Entre el aviso de una fuente y el de otra.
  static const window = Duration(minutes: 10);

  /// Entre lo detectado y lo que el usuario ya registró.
  static const manualDays = 2;
  static const _amountTolerance = 5;

  /// El movimiento de [known] que es el mismo pago que [incoming], o `null`.
  ///
  /// Dos avisos de la **misma** fuente son dos pagos (el banco sí puede cobrar
  /// dos veces), salvo que sea exactamente el mismo mensaje.
  static DetectedTransaction? sameAs(
    ExtractedTransaction incoming,
    Iterable<DetectedTransaction> known,
  ) {
    DetectedTransaction? best;
    Duration? gap;
    for (final k in known) {
      if (_sameMessage(incoming, k)) return k;
      if (k.sources.contains(incoming.source) || !_samePayment(incoming, k)) {
        continue;
      }
      final distance = _distance(incoming, k);
      if (distance > window || (gap != null && distance >= gap)) continue;
      best = k;
      gap = distance;
    }
    return best;
  }

  static bool _sameMessage(ExtractedTransaction a, DetectedTransaction b) =>
      b.sources.contains(a.source) &&
      a.amount != null &&
      a.fingerprint == b.fingerprint &&
      // Lo pegado dos veces llega a horas distintas, pero el mensaje dice la
      // misma.
      (a.source == CaptureSource.manual
          ? a.occurredAt == b.occurredAt
          : a.receivedAt == b.receivedAt);

  static bool _samePayment(ExtractedTransaction a, DetectedTransaction b) =>
      a.amount != null &&
      a.amount == b.amount &&
      (a.type == DetectedType.income) == (b.type == DetectedType.income) &&
      _compatible(a.last4, b.last4, (x, y) => x == y) &&
      _compatible(a.merchantKey, b.merchantKey, MerchantNames.areSame);

  /// Si uno de los dos no lo dice, no se contradicen.
  static bool _compatible(
    String? a,
    String? b,
    bool Function(String a, String b) same,
  ) => a == null || b == null || same(a, b);

  static Duration _distance(ExtractedTransaction a, DetectedTransaction b) {
    final occurred = a.occurredAt.difference(b.occurredAt).abs();
    final received = a.receivedAt.difference(b.receivedAt).abs();
    return occurred < received ? occurred : received;
  }

  /// Un movimiento ya registrado que parece ser [t], o `null`.
  /// [alreadyDetected] son los que nacieron de otro movimiento detectado: esos
  /// no los registró el usuario a mano.
  static TransactionView? alreadyRecorded(
    DetectedTransaction t,
    Iterable<TransactionView> transactions, {
    Set<String> alreadyDetected = const {},
    String? accountId,
  }) {
    final amount = t.amount;
    if (amount == null || t.duplicateDismissed) return null;
    final day = LocalDate.fromDateTime(t.occurredAt);
    for (final r in transactions) {
      if (alreadyDetected.contains(r.id) ||
          !_comparable(t.type, r.type) ||
          r.date.compareTo(day.addDays(-manualDays)) < 0 ||
          r.date.compareTo(day.addDays(manualDays)) > 0) {
        continue;
      }
      // Una compra en dólares puede estar registrada en una cuenta en pesos.
      final recorded = r.amountIn(t.currencyCode);
      if (recorded == null) continue;
      final name = MerchantNames.normalize(r.description ?? '');
      final key = t.merchantKey;
      final sameName =
          key != null && name.isNotEmpty && MerchantNames.areSame(key, name);
      if (recorded == amount) {
        // Con el mismo importe basta el nombre, la cuenta o que falte uno de
        // los nombres: quien anota a mano puede escribir "Almuerzo".
        if (sameName ||
            key == null ||
            name.isEmpty ||
            (accountId != null &&
                r.lines.any((l) => l.accountId == accountId))) {
          return r;
        }
      } else if (sameName &&
          (recorded.minor - amount.minor).abs() * 100 <=
              amount.minor * _amountTolerance) {
        return r;
      }
    }
    return null;
  }

  static bool _comparable(DetectedType detected, TransactionType recorded) =>
      switch (detected) {
        DetectedType.expense =>
          recorded == TransactionType.expense ||
              recorded == TransactionType.sharedExpense ||
              recorded == TransactionType.bankLoanPayment ||
              recorded == TransactionType.cardFee,
        DetectedType.income => recorded == TransactionType.income,
        DetectedType.withdrawal => recorded == TransactionType.transfer,
        DetectedType.cardPayment => recorded == TransactionType.cardPayment,
      };
}

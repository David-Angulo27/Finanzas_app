import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/money/money.dart';
import '../../domain/capture/capture.dart';
import '../../domain/errors.dart';
import '../../domain/ledger/transaction.dart';
import '../database/app_database.dart';

/// Bandeja de movimientos detectados. Solo [confirm] crea una operación:
/// mientras no se confirme, ningún saldo cambia.
final class DriftDetectedRepository implements DetectedRepository {
  const DriftDetectedRepository(this._db, this._ledger);

  final AppDatabase _db;
  final LedgerRepository _ledger;

  $DetectedTransactionTableTable get _table => _db.detectedTransactionTable;

  @override
  Stream<List<DetectedTransaction>> watchPending() =>
      _watch(DetectedStatus.pending, (t) => t.occurredAt);

  @override
  Stream<List<DetectedTransaction>> watchDiscarded() =>
      _watch(DetectedStatus.discarded, (t) => t.resolvedAt);

  Stream<List<DetectedTransaction>> _watch(
    DetectedStatus status,
    GeneratedColumn<DateTime> Function($DetectedTransactionTableTable) order,
  ) =>
      (_db.select(_table)
            ..where((t) => t.status.equalsValue(status))
            ..orderBy([(t) => OrderingTerm.desc(order(t))]))
          .watch()
          .map((rows) => [for (final r in rows) _toDomain(r)]);

  @override
  Future<String> add(ExtractedTransaction extracted) => _db.transaction(
    () async {
      final id = newId();
      final currency =
          extracted.amount?.currencyCode ??
          (await _db.select(_db.userProfileTable).getSingle()).mainCurrencyCode;
      await _db
          .into(_table)
          .insert(
            DetectedTransactionTableCompanion.insert(
              id: id,
              sources: {extracted.source},
              type: extracted.type,
              amount: Value(extracted.amount?.minor),
              currencyCode: currency,
              merchant: Value(extracted.merchant),
              merchantKey: Value(extracted.merchantKey),
              last4: Value(extracted.last4),
              occurredAt: extracted.occurredAt,
              receivedAt: extracted.receivedAt,
              confidence: extracted.confidence,
              layer: extracted.layer,
              templateId: Value(extracted.templateId),
              fingerprint: extracted.fingerprint,
              maskedSnippet: Value(extracted.maskedSnippet),
            ),
          );
      return id;
    },
  );

  @override
  Future<String> confirm(String id, TransactionDraft draft, DateTime now) =>
      _db.transaction(() async {
        // Primero el estado: si ya se revisó, falla sin registrar nada.
        await _changeStatus(
          id,
          from: DetectedStatus.pending,
          DetectedTransactionTableCompanion(
            status: const Value(DetectedStatus.confirmed),
            resolvedAt: Value(now),
            maskedSnippet: const Value(null),
          ),
        );
        final transactionId = await _ledger.record(draft);
        await (_db.update(_table)..where((t) => t.id.equals(id))).write(
          DetectedTransactionTableCompanion(
            transactionId: Value(transactionId),
          ),
        );
        return transactionId;
      });

  @override
  Future<void> confirmAll(Map<String, TransactionDraft> drafts, DateTime now) =>
      _db.transaction(() async {
        for (final MapEntry(key: id, value: draft) in drafts.entries) {
          await confirm(id, draft, now);
        }
      });

  @override
  Future<void> discard(String id, DateTime now) => _changeStatus(
    id,
    from: DetectedStatus.pending,
    DetectedTransactionTableCompanion(
      status: const Value(DetectedStatus.discarded),
      resolvedAt: Value(now),
      // El fragmento ya no hace falta.
      maskedSnippet: const Value(null),
    ),
  );

  @override
  Future<void> restore(String id) => _changeStatus(
    id,
    from: DetectedStatus.discarded,
    const DetectedTransactionTableCompanion(
      status: Value(DetectedStatus.pending),
      resolvedAt: Value(null),
    ),
  );

  Future<void> _changeStatus(
    String id,
    DetectedTransactionTableCompanion changes, {
    required DetectedStatus from,
  }) async {
    final n =
        await (_db.update(_table)
              ..where((t) => t.id.equals(id) & t.status.equalsValue(from)))
            .write(changes.copyWith(updatedAt: Value(DateTime.now())));
    if (n != 1) {
      throw const DomainException('Este movimiento ya se revisó.');
    }
  }

  @override
  Future<int> purgeDiscarded(DateTime now) async {
    final limit = now.subtract(discardedRetention);
    final discarded = await (_db.select(
      _table,
    )..where((t) => t.status.equalsValue(DetectedStatus.discarded))).get();
    final old = [
      for (final r in discarded)
        if (r.resolvedAt?.isBefore(limit) ?? true) r.id,
    ];
    return (_db.delete(_table)..where((t) => t.id.isIn(old))).go();
  }

  @override
  Future<int> deleteUnconfirmed() =>
      (_db.delete(_table)..where(
            (t) =>
                t.status.equalsValue(DetectedStatus.pending) |
                t.status.equalsValue(DetectedStatus.discarded),
          ))
          .go();

  static DetectedTransaction _toDomain(DetectedTransactionRow r) =>
      DetectedTransaction(
        id: r.id,
        sources: r.sources,
        type: r.type,
        amount: switch (r.amount) {
          null => null,
          final minor => Money(minor, r.currencyCode),
        },
        currencyCode: r.currencyCode,
        merchant: r.merchant,
        merchantKey: r.merchantKey,
        last4: r.last4,
        // En la base van en UTC; aquí, en la hora del teléfono.
        occurredAt: r.occurredAt.toLocal(),
        receivedAt: r.receivedAt.toLocal(),
        confidence: r.confidence,
        layer: r.layer,
        status: r.status,
        fingerprint: r.fingerprint,
        recurringRuleId: r.recurringRuleId,
        recurringOccurrence: r.recurringOccurrence,
        dismissedRuleIds: r.dismissedRuleIds,
        duplicateDismissed: r.duplicateDismissed,
        transactionId: r.transactionId,
        maskedSnippet: r.maskedSnippet,
        resolvedAt: r.resolvedAt?.toLocal(),
      );
}

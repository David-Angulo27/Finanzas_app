import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/capture/capture.dart';
import '../../domain/capture/capture_dedupe.dart';
import '../../domain/capture/capture_pipeline.dart';
import '../../domain/capture/merchant_names.dart';
import '../../domain/errors.dart';
import '../../domain/ledger/transaction.dart';
import '../database/app_database.dart';
import 'drift_recurring_repository.dart';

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
  Future<AddedCapture> add(
    ExtractedTransaction extracted, {
    Set<String> matched = const {},
  }) => _db.transaction(() async {
    final known = await _sameAs(extracted, matched);
    if (known != null) {
      await _merge(known, extracted);
      return (id: known.id, isNew: false);
    }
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
    return (id: id, isNew: true);
  });

  /// El mismo pago, ya detectado; también si ya se confirmó o descartó, para
  /// que el segundo aviso no lo reviva.
  Future<DetectedTransaction?> _sameAs(
    ExtractedTransaction e,
    Set<String> matched,
  ) async {
    final amount = e.amount;
    if (amount == null) return null;
    final rows =
        await (_db.select(_table)..where(
              (t) =>
                  t.amount.equals(amount.minor) &
                  t.currencyCode.equals(amount.currencyCode),
            ))
            .get();
    return CaptureDedupe.sameAs(e, rows.map(_toDomain), matched: matched);
  }

  /// Suma la fuente y completa lo que faltaba.
  Future<void> _merge(DetectedTransaction k, ExtractedTransaction e) async {
    if (k.sources.contains(e.source)) return;
    var changes = DetectedTransactionTableCompanion(
      sources: Value({...k.sources, e.source}),
      // La hora del SMS: es la que queda guardada en el teléfono, y así se
      // reconoce que es el mismo si luego se importa.
      receivedAt: e.source == CaptureSource.sms
          ? Value(e.receivedAt)
          : const Value.absent(),
      updatedAt: Value(DateTime.now()),
    );
    if (k.isPending) {
      final last4 = k.last4 ?? e.last4;
      final key = k.merchantKey ?? e.merchantKey;
      final better = e.confidence.index > k.confidence.index;
      changes = changes.copyWith(
        merchant: Value(k.merchant ?? e.merchant),
        merchantKey: Value(key),
        last4: Value(last4),
        fingerprint: Value(
          CapturePipeline.fingerprintOf(
            type: k.type,
            amount: k.amount,
            last4: last4,
            merchantKey: key,
          ),
        ),
        confidence: better ? Value(e.confidence) : const Value.absent(),
        layer: better ? Value(e.layer) : const Value.absent(),
        templateId: better ? Value(e.templateId) : const Value.absent(),
        maskedSnippet: better ? Value(e.maskedSnippet) : const Value.absent(),
      );
    }
    await (_db.update(_table)..where((t) => t.id.equals(k.id))).write(changes);
  }

  @override
  Future<void> improve(String id, ImprovedReading reading) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _table,
        )..where((t) => t.id.equals(id))).getSingleOrNull();
        // Pudo confirmarse o borrarse mientras tanto.
        if (row == null || row.status != DetectedStatus.pending) return;
        final known = _toDomain(row);
        final amount = reading.amount ?? known.amount;
        final merchant = reading.merchant ?? known.merchant;
        final last4 = reading.last4 ?? known.last4;
        final key = merchant == null ? null : MerchantNames.normalize(merchant);
        final merchantKey = key == null || key.isEmpty ? null : key;
        final confidence = amount == null || merchant == null
            ? CaptureConfidence.low
            : reading.layer == ExtractionLayer.learned && last4 != null
            ? CaptureConfidence.high
            : CaptureConfidence.medium;
        await _changeStatus(
          id,
          from: DetectedStatus.pending,
          DetectedTransactionTableCompanion(
            type: Value(reading.type),
            amount: Value(amount?.minor),
            currencyCode: Value(amount?.currencyCode ?? row.currencyCode),
            merchant: Value(merchant),
            merchantKey: Value(merchantKey),
            last4: Value(last4),
            confidence: Value(confidence),
            layer: Value(reading.layer),
            templateId: Value(reading.templateId),
            fingerprint: Value(
              CapturePipeline.fingerprintOf(
                type: reading.type,
                amount: amount,
                last4: last4,
                merchantKey: merchantKey,
              ),
            ),
            maskedSnippet: confidence == CaptureConfidence.low
                ? const Value.absent()
                : const Value(null),
          ),
        );
      });

  @override
  Future<Map<ExtractionLayer, int>> countByLayer() async {
    final count = _table.id.count();
    final rows =
        await (_db.selectOnly(_table)
              ..addColumns([_table.layer, count])
              ..groupBy([_table.layer]))
            .get();
    return {
      for (final r in rows)
        r.readWithConverter(_table.layer)!: r.read(count) ?? 0,
    };
  }

  @override
  Future<void> dismissDuplicate(String id) =>
      (_db.update(_table)..where((t) => t.id.equals(id))).write(
        DetectedTransactionTableCompanion(
          duplicateDismissed: const Value(true),
          updatedAt: Value(DateTime.now()),
        ),
      );

  @override
  Stream<Set<String>> watchRecordedIds() =>
      (_db.select(_table)..where((t) => t.transactionId.isNotNull()))
          .watch()
          .map((rows) => {for (final r in rows) r.transactionId!});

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
  Future<String> linkToRecurring(
    String id, {
    required String ruleId,
    required LocalDate occurrence,
    required Money amount,
    required LocalDate date,
    required DateTime now,
    String? accountId,
    String? debitCardId,
  }) => _db.transaction(() async {
    await _changeStatus(
      id,
      from: DetectedStatus.pending,
      DetectedTransactionTableCompanion(
        status: const Value(DetectedStatus.linkedToRecurring),
        recurringRuleId: Value(ruleId),
        recurringOccurrence: Value(occurrence),
        resolvedAt: Value(now),
        maskedSnippet: const Value(null),
      ),
    );
    final transactionId = await DriftRecurringRepository(_db, _ledger).confirm(
      ruleId,
      occurrence,
      amount: amount,
      date: date,
      accountId: accountId,
      debitCardId: debitCardId,
    );
    await (_db.update(_table)..where((t) => t.id.equals(id))).write(
      DetectedTransactionTableCompanion(transactionId: Value(transactionId)),
    );
    return transactionId;
  });

  @override
  Future<void> dismissRecurring(String id, Set<String> ruleIds) =>
      _db.transaction(() async {
        final row = await (_db.select(
          _table,
        )..where((t) => t.id.equals(id))).getSingle();
        await _changeStatus(
          id,
          from: DetectedStatus.pending,
          DetectedTransactionTableCompanion(
            dismissedRuleIds: Value({...row.dismissedRuleIds, ...ruleIds}),
          ),
        );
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
  void refresh() => _db.markTablesUpdated([_table]);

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

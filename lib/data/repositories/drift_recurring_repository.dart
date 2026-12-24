import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/exchange_rate.dart';
import '../../core/money/money.dart';
import '../../domain/accounts/debit_card.dart';
import '../../domain/errors.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/recurring/recurring.dart';
import '../database/app_database.dart';
import 'drift_rates_repository.dart';
import 'mappers.dart';

/// Movimientos recurrentes. Registrar una ocurrencia y avanzar la regla
/// ocurren en la MISMA transacción de base de datos: no hay duplicados ni
/// ocurrencias perdidas aunque se toque dos veces o se abra la app dos veces.
final class DriftRecurringRepository implements RecurringRepository {
  const DriftRecurringRepository(this._db, this._ledger);

  final AppDatabase _db;
  final LedgerRepository _ledger;

  @override
  Stream<List<RecurringRule>> watchRules() => _db
      .customSelect(
        'SELECT r.*, a.name AS account_name, b.name AS to_account_name, '
        '  c.name AS category_name, c.emoji AS category_emoji, '
        '  d.name AS debit_card_name, d.last_digits AS debit_card_digits '
        'FROM recurring_rules r '
        'JOIN accounts a ON a.id = r.account_id '
        'LEFT JOIN accounts b ON b.id = r.to_account_id '
        'LEFT JOIN categories c ON c.id = r.category_id '
        'LEFT JOIN debit_cards d ON d.id = r.debit_card_id '
        'ORDER BY r.paused_at IS NOT NULL, r.next_date, r.created_at',
        readsFrom: {
          _db.recurringRuleTable,
          _db.accountTable,
          _db.categoryTable,
          _db.debitCardTable,
        },
      )
      .watch()
      .map(
        (rows) => [
          for (final row in rows)
            _toDomain(
              _db.recurringRuleTable.map(row.data),
              accountName: row.read<String>('account_name'),
              toAccountName: row.readNullable<String>('to_account_name'),
              categoryName: row.readNullable<String>('category_name'),
              categoryEmoji: row.readNullable<String>('category_emoji'),
              debitCardLabel: switch (row.readNullable<String>(
                'debit_card_name',
              )) {
                final name? => DebitCard.labelFor(
                  name,
                  row.readNullable<String>('debit_card_digits'),
                ),
                null => null,
              },
            ),
        ],
      );

  static RecurringRule _toDomain(
    RecurringRuleRow r, {
    String? accountName,
    String? toAccountName,
    String? categoryName,
    String? categoryEmoji,
    String? debitCardLabel,
  }) => RecurringRule(
    id: r.id,
    type: r.type,
    amount: Money(r.amount, r.currencyCode),
    exchange: switch ((
      originalMoney(r.originalAmount, r.originalCurrency),
      r.exchangeRate,
    )) {
      (final original?, final micros?) => CurrencyExchange(
        original: original,
        rate: ExchangeRate.of(original.currencyCode, r.currencyCode, micros),
      ),
      _ => null,
    },
    accountId: r.accountId,
    toAccountId: r.toAccountId,
    categoryId: r.categoryId,
    description: r.description,
    frequency: r.frequency,
    startDate: r.startDate,
    endDate: r.endDate,
    nextDate: r.nextDate,
    isAutomatic: r.isAutomatic,
    isPaused: r.pausedAt != null,
    priority: r.priority,
    isSavings: r.isSavings,
    debitCardId: r.debitCardId,
    debitCardLabel: debitCardLabel,
    accountName: accountName,
    toAccountName: toAccountName,
    categoryName: categoryName,
    categoryEmoji: categoryEmoji,
  );

  @override
  Future<String> create(RecurringInput input, {LocalDate? today}) =>
      _db.transaction(() async {
        await _validate(input);
        final id = newId();
        await _db
            .into(_db.recurringRuleTable)
            .insert(
              RecurringRuleTableCompanion.insert(
                id: id,
                type: input.type,
                amount: input.amount.minor,
                currencyCode: input.amount.currencyCode,
                accountId: input.accountId,
                toAccountId: Value(input.toAccountId),
                categoryId: Value(input.categoryId),
                description: Value(cleanOptional(input.description)),
                frequency: input.frequency,
                startDate: input.startDate,
                endDate: Value(input.endDate),
                nextDate: RecurrenceRules.nextAfterSave(
                  current: null,
                  startDate: input.startDate,
                  frequency: input.frequency,
                  isAutomatic: input.isAutomatic,
                  today: today ?? input.startDate,
                ),
                isAutomatic: Value(input.isAutomatic),
                priority: Value(input.priority),
                isSavings: Value(input.isSavings),
                debitCardId: Value(input.debitCardId),
                originalAmount: Value(input.exchange?.original.minor),
                originalCurrency: Value(input.exchange?.original.currencyCode),
                exchangeRate: Value(input.exchange?.rate.micros),
              ),
            );
        await _rememberRate(input);
        return id;
      });

  @override
  Future<void> update(
    String id,
    RecurringInput input, {
    required LocalDate today,
  }) => _db.transaction(() async {
    await _validate(input);
    final current = await _get(id);
    final next = RecurrenceRules.nextAfterSave(
      current: _toDomain(current),
      startDate: input.startDate,
      frequency: input.frequency,
      isAutomatic: input.isAutomatic,
      today: today,
      lastRecorded: await _lastRecorded(id),
    );
    await (_db.update(
      _db.recurringRuleTable,
    )..where((r) => r.id.equals(id))).write(
      RecurringRuleTableCompanion(
        type: Value(input.type),
        amount: Value(input.amount.minor),
        currencyCode: Value(input.amount.currencyCode),
        accountId: Value(input.accountId),
        toAccountId: Value(input.toAccountId),
        categoryId: Value(input.categoryId),
        description: Value(cleanOptional(input.description)),
        frequency: Value(input.frequency),
        startDate: Value(input.startDate),
        endDate: Value(input.endDate),
        nextDate: Value(next),
        isAutomatic: Value(input.isAutomatic),
        priority: Value(input.priority),
        isSavings: Value(input.isSavings),
        debitCardId: Value(input.debitCardId),
        originalAmount: Value(input.exchange?.original.minor),
        originalCurrency: Value(input.exchange?.original.currencyCode),
        exchangeRate: Value(input.exchange?.rate.micros),
        updatedAt: Value(DateTime.now()),
      ),
    );
    if (input.exchange?.rate.micros != current.exchangeRate) {
      await _rememberRate(input);
    }
  });

  @override
  Future<int> repairDates(LocalDate today) => _db.transaction(() async {
    var repaired = 0;
    for (final row in await _db.select(_db.recurringRuleTable).get()) {
      final next = RecurrenceRules.repairedNext(
        _toDomain(row),
        today,
        lastRecorded: await _lastRecorded(row.id),
      );
      if (next == row.nextDate) continue;
      await (_db.update(
        _db.recurringRuleTable,
      )..where((r) => r.id.equals(row.id))).write(
        RecurringRuleTableCompanion(
          nextDate: Value(next),
          updatedAt: Value(DateTime.now()),
        ),
      );
      repaired++;
    }
    return repaired;
  });

  /// Fecha del último movimiento que registró la regla. También cuenta uno
  /// eliminado: su fecha no vuelve a quedar pendiente.
  Future<LocalDate?> _lastRecorded(String ruleId) async {
    final row = await _db
        .customSelect(
          'SELECT MAX(date) AS d FROM transactions '
          'WHERE recurring_rule_id = ?',
          variables: [Variable.withString(ruleId)],
        )
        .getSingle();
    final date = row.readNullable<String>('d');
    return date == null ? null : LocalDate.parse(date);
  }

  Future<void> _rememberRate(RecurringInput input) async {
    if (input.exchange?.rate case final rate?) {
      await DriftRatesRepository(_db).saveExchangeRate(rate);
    }
  }

  @override
  Future<void> setPaused(String id, {required bool paused, LocalDate? today}) =>
      _db.transaction(() async {
        final current = await _get(id);
        final from = today ?? LocalDate.fromDateTime(DateTime.now());
        await (_db.update(
          _db.recurringRuleTable,
        )..where((r) => r.id.equals(id))).write(
          RecurringRuleTableCompanion(
            pausedAt: Value(paused ? DateTime.now() : null),
            // Al reactivar, lo que pasó mientras estaba en pausa no queda
            // pendiente.
            nextDate: paused || current.nextDate.isAfter(from)
                ? const Value.absent()
                : Value(
                    RecurrenceRules.firstOnOrAfter(
                      current.startDate,
                      current.frequency,
                      from,
                    ),
                  ),
            updatedAt: Value(DateTime.now()),
          ),
        );
      });

  @override
  Future<void> delete(String id) => _db.transaction(() async {
    final rule = await _get(id);
    if (rule.isSavings && await _hasHistory(id)) {
      throw const DomainException(
        'Este aporte ya tiene historial: termínalo para conservarlo.',
      );
    }
    final n = await (_db.delete(
      _db.recurringRuleTable,
    )..where((r) => r.id.equals(id))).go();
    if (n != 1) throw const DomainException('La regla no existe.');
  });

  @override
  Future<void> finish(String id) => _db.transaction(() async {
    final rule = await _get(id);
    if (!await _hasHistory(id)) {
      await (_db.delete(
        _db.recurringRuleTable,
      )..where((r) => r.id.equals(id))).go();
      return;
    }
    // Termina el día antes de la próxima fecha: lo que faltaba confirmar se
    // descarta y lo ya decidido queda en el historial.
    final end = rule.nextDate.addDays(-1);
    await (_db.update(
      _db.recurringRuleTable,
    )..where((r) => r.id.equals(id))).write(
      RecurringRuleTableCompanion(
        startDate: end.isBefore(rule.startDate)
            ? Value(end)
            : const Value.absent(),
        endDate: Value(end),
        pausedAt: const Value(null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  });

  /// Si la regla ya registró u omitió alguna fecha.
  Future<bool> _hasHistory(String id) async {
    final row = await _db
        .customSelect(
          'SELECT EXISTS (SELECT 1 FROM recurring_occurrences '
          '  WHERE rule_id = ?1) '
          '  OR EXISTS (SELECT 1 FROM transactions '
          '  WHERE recurring_rule_id = ?1) AS h',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return row.read<bool>('h');
  }

  @override
  Stream<List<RecurringOccurrence>> watchHistory(String ruleId) => _db
      .customSelect(
        'SELECT o.rule_id, o.date, o.status, t.id AS transaction_id, '
        '  (SELECT e.amount FROM entries e WHERE e.transaction_id = t.id '
        '   ORDER BY e.amount < 0 DESC, ABS(e.amount) DESC LIMIT 1) AS amount, '
        '  (SELECT e.currency_code FROM entries e '
        '   WHERE e.transaction_id = t.id '
        '   ORDER BY e.amount < 0 DESC, ABS(e.amount) DESC LIMIT 1) '
        '   AS currency_code '
        'FROM recurring_occurrences o '
        'LEFT JOIN transactions t '
        '  ON t.id = o.transaction_id AND t.deleted_at IS NULL '
        'WHERE o.rule_id = ? '
        'ORDER BY o.date DESC',
        variables: [Variable.withString(ruleId)],
        readsFrom: {
          _db.recurringOccurrenceTable,
          _db.transactionTable,
          _db.entryTable,
        },
      )
      .watch()
      .map(
        (rows) => [
          for (final row in rows)
            RecurringOccurrence(
              ruleId: row.read<String>('rule_id'),
              date: LocalDate.parse(row.read<String>('date')),
              status: OccurrenceStatus.values.byName(
                row.read<String>('status'),
              ),
              transactionId: row.readNullable<String>('transaction_id'),
              amount: switch ((
                row.readNullable<int>('amount'),
                row.readNullable<String>('currency_code'),
              )) {
                (final minor?, final code?) => Money(minor.abs(), code),
                _ => null,
              },
            ),
        ],
      );

  @override
  Future<String> confirm(
    String ruleId,
    LocalDate occurrence, {
    Money? amount,
    CurrencyExchange? exchange,
    LocalDate? date,
    String? accountId,
    String? debitCardId,
  }) => _db.transaction(() async {
    final rule = await _pendingRule(ruleId, occurrence);
    final id = await _record(
      rule,
      occurrence,
      amount: amount,
      exchange: exchange,
      date: date,
      accountId: accountId,
      debitCardId: debitCardId,
    );
    await _log(rule, occurrence, OccurrenceStatus.confirmed, id);
    await _advance(rule, occurrence);
    return id;
  });

  @override
  Future<void> skip(String ruleId, LocalDate occurrence) =>
      _db.transaction(() async {
        final rule = await _pendingRule(ruleId, occurrence);
        await _log(rule, occurrence, OccurrenceStatus.skipped, null);
        await _advance(rule, occurrence);
      });

  @override
  Future<int> generateAutomatic(LocalDate today) => _db.transaction(() async {
    final rows =
        await (_db.select(_db.recurringRuleTable)..where(
              (r) =>
                  r.isAutomatic.equals(true) &
                  r.pausedAt.isNull() &
                  r.nextDate.isSmallerOrEqualValue(today.toIso()),
            ))
            .get();
    var generated = 0;
    for (final row in rows) {
      final rule = _toDomain(row);
      final dates = RecurrenceRules.occurrencesUntil(rule, today);
      if (dates.isEmpty) continue;
      // Se valida antes de escribir: si una regla quedó inválida (p. ej. su
      // cuenta se archivó), se deja pendiente sin bloquear las demás.
      try {
        await _ledger.validate(rule.draftFor(dates.first));
      } on DomainException {
        continue;
      }
      // Sin saldo suficiente, esa fecha y las siguientes quedan pendientes: se
      // reintentan la próxima vez que se abra la app (D70).
      LocalDate? last;
      for (final d in dates) {
        final String id;
        try {
          id = await _record(rule, d);
        } on DomainException {
          break;
        }
        await _log(rule, d, OccurrenceStatus.confirmed, id);
        last = d;
        generated++;
      }
      if (last != null) await _advance(rule, last);
    }
    return generated;
  });

  Future<String> _record(
    RecurringRule rule,
    LocalDate occurrence, {
    Money? amount,
    CurrencyExchange? exchange,
    LocalDate? date,
    String? accountId,
    String? debitCardId,
  }) async {
    final id = await _ledger.record(
      rule.draftFor(
        date ?? occurrence,
        amount: amount,
        exchange: exchange,
        accountId: accountId,
        debitCardId: debitCardId,
      ),
    );
    await (_db.update(_db.transactionTable)..where((t) => t.id.equals(id)))
        .write(TransactionTableCompanion(recurringRuleId: Value(rule.id)));
    return id;
  }

  /// Guarda qué se hizo con la fecha (D101). Si una regla editada vuelve a
  /// ofrecer una fecha ya decidida, queda la última decisión: lo que impide
  /// registrar dos veces es la próxima fecha, que avanza en la misma
  /// transacción.
  Future<void> _log(
    RecurringRule rule,
    LocalDate occurrence,
    OccurrenceStatus status,
    String? transactionId,
  ) => _db
      .into(_db.recurringOccurrenceTable)
      .insertOnConflictUpdate(
        RecurringOccurrenceTableCompanion.insert(
          ruleId: rule.id,
          date: occurrence,
          status: status,
          transactionId: Value(transactionId),
          updatedAt: Value(DateTime.now()),
        ),
      );

  Future<void> _advance(RecurringRule rule, LocalDate occurrence) =>
      (_db.update(
        _db.recurringRuleTable,
      )..where((r) => r.id.equals(rule.id))).write(
        RecurringRuleTableCompanion(
          nextDate: Value(
            RecurrenceRules.next(occurrence, rule.frequency, rule.startDate),
          ),
          updatedAt: Value(DateTime.now()),
        ),
      );

  /// La regla, solo si [occurrence] es su próxima ocurrencia pendiente.
  Future<RecurringRule> _pendingRule(String id, LocalDate occurrence) async {
    final rule = _toDomain(await _get(id));
    if (rule.isPaused) {
      throw const DomainException('Esta regla está en pausa.');
    }
    if (rule.nextDate != occurrence || rule.isFinished) {
      throw const DomainException('Esta ocurrencia ya se registró u omitió.');
    }
    return rule;
  }

  Future<RecurringRuleRow> _get(String id) async {
    final row = await (_db.select(
      _db.recurringRuleTable,
    )..where((r) => r.id.equals(id))).getSingleOrNull();
    if (row == null) throw const DomainException('La regla no existe.');
    return row;
  }

  Future<void> _validate(RecurringInput input) async {
    RecurrenceRules.validate(input);
    await _ledger.validate(input.templateDraft);
  }
}

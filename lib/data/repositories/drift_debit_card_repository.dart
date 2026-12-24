import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/money/money.dart';
import '../../domain/accounts/card_pocket.dart';
import '../../domain/accounts/debit_card.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';
import 'mappers.dart';

final class DriftDebitCardRepository implements DebitCardRepository {
  const DriftDebitCardRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<DebitCard>> watchAll() =>
      (_db.select(_db.debitCardTable)..orderBy([
            (c) => OrderingTerm.asc(c.name),
            (c) => OrderingTerm.asc(c.createdAt),
          ]))
          .watch()
          .map((rows) => [for (final r in rows) r.toDomain()]);

  @override
  Future<String> create(DebitCardInput input) => _db.transaction(() async {
    final clean = await _validate(input);
    final id = newId();
    await _db
        .into(_db.debitCardTable)
        .insert(
          DebitCardTableCompanion.insert(
            id: id,
            accountId: input.accountId,
            name: clean.name,
            lastDigits: Value(clean.lastDigits),
          ),
        );
    return id;
  });

  @override
  Future<void> update(String id, DebitCardInput input) =>
      _db.transaction(() async {
        final current = await _get(id);
        if (current.accountId != input.accountId && await _isUsed(id)) {
          throw const DomainException(
            'Esta tarjeta ya tiene pagos registrados: no se puede cambiar su '
            'cuenta. Crea una tarjeta nueva para la otra cuenta.',
          );
        }
        final clean = await _validate(
          input,
          allowArchivedAccount: current.accountId == input.accountId,
        );
        await (_db.update(
          _db.debitCardTable,
        )..where((c) => c.id.equals(id))).write(
          DebitCardTableCompanion(
            accountId: Value(input.accountId),
            // En otra cuenta, el bolsillo ya no tiene de dónde salir.
            separateSince: current.accountId == input.accountId
                ? const Value.absent()
                : const Value(null),
            name: Value(clean.name),
            lastDigits: Value(clean.lastDigits),
            updatedAt: Value(DateTime.now()),
          ),
        );
      });

  /// Al archivarla, su bolsillo vuelve a la cuenta y sus recurrentes se
  /// cobran a la cuenta (D104): si no, no se podrían registrar.
  @override
  Future<void> setArchived(String id, {required bool archived}) =>
      _db.transaction(() async {
        await _get(id);
        await (_db.update(
          _db.debitCardTable,
        )..where((c) => c.id.equals(id))).write(
          DebitCardTableCompanion(
            archivedAt: Value(archived ? DateTime.now() : null),
            separateSince: archived ? const Value(null) : const Value.absent(),
            updatedAt: Value(DateTime.now()),
          ),
        );
        if (archived) {
          await (_db.update(
            _db.recurringRuleTable,
          )..where((r) => r.debitCardId.equals(id))).write(
            RecurringRuleTableCompanion(
              debitCardId: const Value(null),
              updatedAt: Value(DateTime.now()),
            ),
          );
        }
      });

  @override
  Future<void> setSeparate(String id, {required bool separate}) =>
      _db.transaction(() async {
        final card = await _get(id);
        if (separate && card.archivedAt != null) {
          throw const DomainException(
            'La tarjeta está archivada. Reactívala para manejarla aparte.',
          );
        }
        // La hora de SQLite, como `created_at`: así se comparan sin desfase.
        // Si ya se manejaba aparte, sigue desde la misma hora.
        await _db.customUpdate(
          'UPDATE debit_cards SET separate_since = '
          '${separate ? 'COALESCE(separate_since, CURRENT_TIMESTAMP)' : 'NULL'}'
          ', updated_at = CURRENT_TIMESTAMP WHERE id = ?',
          variables: [Variable.withString(id)],
          updates: {_db.debitCardTable},
        );
      });

  @override
  Stream<PocketSplit> watchSplit(String accountId) => _db
      .customSelect(
        'SELECT 1',
        readsFrom: {
          _db.accountTable,
          _db.entryTable,
          _db.transactionTable,
          _db.debitCardTable,
          _db.cardPocketMoveTable,
        },
      )
      .watch()
      .asyncMap((_) => _split(accountId));

  @override
  Future<void> movePocket(
    String cardId,
    Money amount, {
    required bool toCard,
  }) => _db.transaction(() async {
    final card = (await _get(cardId)).toDomain();
    final account = await (_db.select(
      _db.accountTable,
    )..where((a) => a.id.equals(card.accountId))).getSingle();
    if (account.archivedAt != null) {
      throw const DomainException(
        'La cuenta está archivada. Reactívala para mover dinero.',
      );
    }
    CardPocketRules.checkMove(
      await _split(card.accountId),
      card,
      amount,
      toCard: toCard,
    );
    await _db
        .into(_db.cardPocketMoveTable)
        .insert(
          CardPocketMoveTableCompanion.insert(
            id: newId(),
            debitCardId: cardId,
            amount: toCard ? amount.minor : -amount.minor,
            currencyCode: amount.currencyCode,
          ),
        );
  });

  /// El reparto de hoy: el saldo derivado (como en Cuentas), las tarjetas de
  /// la cuenta y, si alguna se maneja aparte, lo que pasó desde entonces.
  Future<PocketSplit> _split(String accountId) async {
    final balanceRow = await _db
        .customSelect(
          'SELECT a.currency_code, a.opening_balance + COALESCE(('
          '  SELECT SUM(e.amount) FROM entries e '
          '  JOIN transactions t ON t.id = e.transaction_id '
          '  WHERE e.account_id = a.id AND t.deleted_at IS NULL'
          '), 0) AS balance FROM accounts a WHERE a.id = ?',
          variables: [Variable.withString(accountId)],
        )
        .getSingleOrNull();
    if (balanceRow == null) {
      throw const DomainException('La cuenta no existe.');
    }
    final balance = Money(
      balanceRow.read<int>('balance'),
      balanceRow.read<String>('currency_code'),
    );
    final cards = [
      for (final r in await (_db.select(
        _db.debitCardTable,
      )..where((c) => c.accountId.equals(accountId))).get())
        r.toDomain(),
    ];
    if (!cards.any((c) => c.isSeparate)) {
      return CardPocketRules.split(balance: balance, cards: cards, events: []);
    }
    // Se compara en SQL, texto con texto: las dos horas vienen de SQLite.
    const since =
        '(SELECT MIN(separate_since) FROM debit_cards '
        'WHERE account_id = ?1 AND archived_at IS NULL)';
    final moves = await _db
        .customSelect(
          'SELECT m.amount, m.created_at, m.debit_card_id '
          'FROM card_pocket_moves m '
          'JOIN debit_cards d ON d.id = m.debit_card_id '
          'WHERE d.account_id = ?1 AND m.created_at >= $since',
          variables: [Variable.withString(accountId)],
        )
        .get();
    final lines = await _db
        .customSelect(
          'SELECT e.amount, t.created_at, t.debit_card_id '
          'FROM entries e JOIN transactions t ON t.id = e.transaction_id '
          'WHERE e.account_id = ?1 AND t.deleted_at IS NULL '
          'AND t.created_at >= $since',
          variables: [Variable.withString(accountId)],
        )
        .get();
    // SQLite guarda la hora al segundo: en el mismo segundo, los pasos al
    // bolsillo van antes que los pagos (por eso se listan primero).
    return CardPocketRules.split(
      balance: balance,
      cards: cards,
      events: [
        for (final m in moves)
          PocketEvent.move(
            at: m.read<DateTime>('created_at'),
            cardId: m.read<String>('debit_card_id'),
            amount: m.read<int>('amount'),
          ),
        for (final l in lines)
          PocketEvent.line(
            at: l.read<DateTime>('created_at'),
            effect: l.read<int>('amount'),
            cardId: l.readNullable<String>('debit_card_id'),
          ),
      ],
    );
  }

  @override
  Future<void> deleteIfUnused(String id) => _db.transaction(() async {
    await _get(id);
    if (await _isUsed(id)) {
      throw const DomainException(
        'Esta tarjeta tiene pagos registrados: no se puede eliminar sin '
        'perder ese dato. Puedes archivarla.',
      );
    }
    await (_db.delete(_db.debitCardTable)..where((c) => c.id.equals(id))).go();
  });

  /// Usada por cualquier operación, incluso eliminada (se puede deshacer),
  /// por un recurrente o por su bolsillo (D104).
  Future<bool> _isUsed(String id) async {
    final row = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM transactions WHERE debit_card_id = ?1) '
          'OR EXISTS(SELECT 1 FROM recurring_rules WHERE debit_card_id = ?1) '
          'OR EXISTS(SELECT 1 FROM card_pocket_moves WHERE debit_card_id = ?1) '
          'AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return row.read<bool>('used');
  }

  Future<DebitCardRow> _get(String id) async {
    final row = await (_db.select(
      _db.debitCardTable,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    if (row == null) throw const DomainException('La tarjeta no existe.');
    return row;
  }

  Future<({String name, String? lastDigits})> _validate(
    DebitCardInput input, {
    bool allowArchivedAccount = false,
  }) async {
    final account = await (_db.select(
      _db.accountTable,
    )..where((a) => a.id.equals(input.accountId))).getSingleOrNull();
    return DebitCardRules.validate(
      input,
      account?.toDomain(),
      keepsArchivedAccount: allowArchivedAccount,
    );
  }
}

import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/debts/debt.dart';
import '../../domain/errors.dart';
import '../../domain/ledger/ledger_rules.dart';
import '../../domain/ledger/transaction.dart';
import '../database/app_database.dart';
import 'mappers.dart';

/// Personas y deudas. Cada deuda es una cuenta interna con sus datos en
/// `debt_details`; el préstamo y los pagos son movimientos del libro
/// (pasan por `LedgerRules`), así lo pendiente siempre se deriva.
final class DriftDebtRepository implements DebtRepository {
  const DriftDebtRepository(this._db, this._ledger);

  final AppDatabase _db;
  final LedgerRepository _ledger;

  // ------------------------------------------------------------- Personas

  @override
  Stream<List<Person>> watchPeople() =>
      (_db.select(_db.personTable)..orderBy([
            (p) => OrderingTerm.asc(p.archivedAt.isNotNull()),
            (p) => OrderingTerm.asc(p.name.lower()),
          ]))
          .watch()
          .map((rows) => [for (final r in rows) r.toDomain()]);

  @override
  Future<String> createPerson(PersonInput input) => _db.transaction(() async {
    final name = cleanName(input.name, what: 'persona');
    await _checkUniquePerson(name);
    final id = newId();
    await _db
        .into(_db.personTable)
        .insert(
          PersonTableCompanion.insert(
            id: id,
            name: name,
            note: Value(cleanOptional(input.note)),
          ),
        );
    return id;
  });

  @override
  Future<void> updatePerson(String id, PersonInput input) => _db.transaction(
    () async {
      await _person(id);
      final name = cleanName(input.name, what: 'persona');
      await _checkUniquePerson(name, exceptId: id);
      await (_db.update(_db.personTable)..where((p) => p.id.equals(id))).write(
        PersonTableCompanion(
          name: Value(name),
          note: Value(cleanOptional(input.note)),
          updatedAt: Value(DateTime.now()),
        ),
      );
    },
  );

  @override
  Future<void> setPersonArchived(String id, {required bool archived}) async {
    await _person(id);
    await (_db.update(_db.personTable)..where((p) => p.id.equals(id))).write(
      PersonTableCompanion(
        archivedAt: Value(archived ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> deletePersonIfUnused(String id) => _db.transaction(() async {
    await _person(id);
    final used = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM debt_details WHERE person_id = ?) '
          'AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    if (used.read<bool>('used')) {
      throw const DomainException(
        'Esta persona tiene deudas registradas: no se puede eliminar sin '
        'perder historial. Puedes archivarla.',
      );
    }
    await (_db.delete(_db.personTable)..where((p) => p.id.equals(id))).go();
  });

  Future<PersonRow> _person(String id) async {
    final row = await (_db.select(
      _db.personTable,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (row == null) throw const DomainException('La persona no existe.');
    return row;
  }

  Future<void> _checkUniquePerson(String name, {String? exceptId}) async {
    final rows = await _db
        .customSelect(
          'SELECT id FROM people WHERE lower(name) = lower(?)',
          variables: [Variable.withString(name)],
        )
        .get();
    if (rows.any((r) => r.read<String>('id') != exceptId)) {
      throw DomainException('Ya existe una persona llamada "$name".');
    }
  }

  // --------------------------------------------------------------- Deudas

  @override
  Stream<List<Debt>> watchDebts() => _db
      .customSelect(
        'SELECT a.*, d.due_date, p.id AS p_id, p.name AS p_name, '
        '  p.note AS p_note, p.archived_at AS p_archived, '
        '  a.opening_balance + COALESCE(SUM(CASE WHEN t.deleted_at IS NULL '
        '    THEN e.amount ELSE 0 END), 0) AS balance, '
        '  COALESCE(SUM(CASE WHEN t.deleted_at IS NULL AND t.type = ? '
        '    THEN e.amount ELSE 0 END), 0) AS paid_signed '
        'FROM accounts a '
        'JOIN debt_details d ON d.account_id = a.id '
        'JOIN people p ON p.id = d.person_id '
        'LEFT JOIN entries e ON e.account_id = a.id '
        'LEFT JOIN transactions t ON t.id = e.transaction_id '
        'GROUP BY a.id '
        'ORDER BY d.due_date IS NULL, d.due_date, a.opening_date DESC, '
        '  a.created_at DESC',
        variables: [Variable.withString(TransactionType.debtPayment.name)],
        readsFrom: {
          _db.accountTable,
          _db.debtDetailsTable,
          _db.personTable,
          _db.entryTable,
          _db.transactionTable,
        },
      )
      .watch()
      .map(
        (rows) => [
          for (final r in rows)
            () {
              final account = _db.accountTable.map(r.data).toDomain();
              final code = account.currencyCode;
              final due = r.readNullable<String>('due_date');
              return Debt(
                account: account,
                person: Person(
                  id: r.read<String>('p_id'),
                  name: r.read<String>('p_name'),
                  note: r.readNullable<String>('p_note'),
                  isArchived: r.readNullable<String>('p_archived') != null,
                ),
                balance: Money(r.read<int>('balance'), code),
                paid: Money(r.read<int>('paid_signed'), code).abs(),
                dueDate: due == null ? null : LocalDate.parse(due),
              );
            }(),
        ],
      );

  @override
  Future<String> createDebt(DebtInput input) => _db.transaction(() async {
    DebtRules.validate(input);
    final person = await _person(input.personId);
    if (person.archivedAt != null) {
      throw DomainException(
        '"${person.name}" está archivada. Reactívala para registrar deudas.',
      );
    }
    final movesMoney = input.accountId != null;
    final id = newId();
    await _db
        .into(_db.accountTable)
        .insert(
          AccountTableCompanion.insert(
            id: id,
            name: input.description.trim(),
            kind: input.direction.kind,
            currencyCode: input.amount.currencyCode,
            // Si el dinero se mueve ahora, la deuda nace del préstamo; si ya
            // existía, es el saldo inicial (como la deuda inicial de una
            // tarjeta).
            openingBalance: Value(
              movesMoney
                  ? 0
                  : DebtRules.openingBalance(
                      input.direction,
                      input.amount,
                    ).minor,
            ),
            openingDate: input.date,
          ),
        );
    await _db
        .into(_db.debtDetailsTable)
        .insert(
          DebtDetailsTableCompanion.insert(
            accountId: id,
            personId: person.id,
            dueDate: Value(input.dueDate),
          ),
        );
    if (movesMoney) {
      await _ledger.record(
        LoanDraft(
          date: input.date,
          amount: input.moved?.amount ?? input.amount,
          exchange: switch (input.moved) {
            null => null,
            final moved => CurrencyExchange(
              original: input.amount,
              rate: moved.rate,
            ),
          },
          accountId: input.accountId!,
          debtId: id,
          description: input.description,
        ),
      );
    }
    return id;
  });

  @override
  Future<void> updateDebt(String id, DebtEditInput input) => _db.transaction(
    () async {
      final account = await _debtAccount(id);
      DebtRules.validateEdit(input, date: account.openingDate);
      await _person(input.personId);
      if (input.initialAmount.currencyCode != account.currencyCode) {
        throw const DomainException(
          'El importe debe estar en la moneda de la deuda.',
        );
      }
      final direction = DebtDirection.of(account.kind);
      await (_db.update(_db.accountTable)..where((a) => a.id.equals(id))).write(
        AccountTableCompanion(
          name: Value(input.description.trim()),
          openingBalance: Value(
            DebtRules.openingBalance(direction, input.initialAmount).minor,
          ),
          updatedAt: Value(DateTime.now()),
        ),
      );
      await (_db.update(
        _db.debtDetailsTable,
      )..where((d) => d.accountId.equals(id))).write(
        DebtDetailsTableCompanion(
          personId: Value(input.personId),
          dueDate: Value(input.dueDate),
          updatedAt: Value(DateTime.now()),
        ),
      );
      // Bajar el importe inicial por debajo de lo ya pagado se rechaza.
      final balance = await _db
          .customSelect(
            'SELECT a.opening_balance + COALESCE((SELECT SUM(e.amount) '
            'FROM entries e JOIN transactions t ON t.id = e.transaction_id '
            'WHERE e.account_id = a.id AND t.deleted_at IS NULL), 0) AS b '
            'FROM accounts a WHERE a.id = ?',
            variables: [Variable.withString(id)],
          )
          .getSingle();
      LedgerRules.checkDebtBalance(
        name: input.description.trim(),
        kind: account.kind,
        balance: Money(balance.read<int>('b'), account.currencyCode),
      );
    },
  );

  @override
  Future<void> deleteDebtIfUnused(String id) => _db.transaction(() async {
    await _debtAccount(id);
    final used = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM entries WHERE account_id = ?) AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    if (used.read<bool>('used')) {
      throw const DomainException(
        'Esta deuda tiene movimientos (préstamo o pagos). Elimínalos desde el '
        'historial si fueron un error.',
      );
    }
    await (_db.delete(_db.accountTable)..where((a) => a.id.equals(id))).go();
  });

  Future<Account> _debtAccount(String id) async {
    final row = await (_db.select(
      _db.accountTable,
    )..where((a) => a.id.equals(id))).getSingleOrNull();
    if (row == null || !row.kind.isPersonDebt) {
      throw const DomainException('La deuda no existe.');
    }
    return row.toDomain();
  }
}

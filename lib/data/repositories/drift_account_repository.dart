import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/errors.dart';
import '../../domain/institutions/account_look.dart';
import '../database/app_database.dart';
import 'funds_guard.dart';
import 'mappers.dart';

final class DriftAccountRepository implements AccountRepository {
  const DriftAccountRepository(this._db);

  final AppDatabase _db;

  /// Saldo = saldo inicial + suma de partidas de operaciones NO eliminadas.
  /// Es la versión SQL de `BalanceCalculator.balanceOf`; las pruebas verifican
  /// que ambas coinciden.
  @override
  Stream<List<AccountBalance>> watchBalances() => _db
      .customSelect(
        'SELECT a.*, a.opening_balance + COALESCE(SUM('
        '  CASE WHEN t.deleted_at IS NULL THEN e.amount ELSE 0 END'
        '), 0) AS balance '
        'FROM accounts a '
        'LEFT JOIN entries e ON e.account_id = a.id '
        'LEFT JOIN transactions t ON t.id = e.transaction_id '
        'GROUP BY a.id '
        'ORDER BY a.archived_at IS NOT NULL, a.sort_order, a.name',
        readsFrom: {_db.accountTable, _db.entryTable, _db.transactionTable},
      )
      .watch()
      .map(
        (rows) => [
          for (final row in rows)
            () {
              final account = _db.accountTable.map(row.data).toDomain();
              return AccountBalance(
                account,
                Money(row.read<int>('balance'), account.currencyCode),
              );
            }(),
        ],
      );

  @override
  Future<String> create(AccountInput input) => _db.transaction(() async {
    final name = cleanName(input.name, what: 'cuenta');
    await _checkUniqueName(name);
    _checkInput(input);
    if (input.openingBalance.isNegative) {
      throw const DomainException('El saldo inicial no puede ser negativo.');
    }
    final id = newId();
    final maxOrder = await _maxSortOrder();
    await _db
        .into(_db.accountTable)
        .insert(
          AccountTableCompanion.insert(
            id: id,
            name: name,
            kind: input.kind,
            currencyCode: input.currencyCode,
            openingBalance: Value(input.openingBalance.minor),
            openingDate: input.openingDate,
            institution: Value(cleanOptional(input.institution)),
            lastDigits: Value(cleanLastDigits(input.lastDigits)),
            sortOrder: Value(maxOrder + 1),
          ).withLook(
            input.look ??
                AccountLook.detected(
                  name: name,
                  institution: input.institution,
                  isCash: input.kind == AccountKind.cash,
                ),
          ),
        );
    return id;
  });

  @override
  Future<void> update(String id, AccountInput input) => guardFunds(
    _db,
    () async {
      final current = await _get(id);
      final name = cleanName(input.name, what: 'cuenta');
      await _checkUniqueName(name, exceptId: id);
      _checkInput(input);

      if (input.currencyCode != current.currencyCode && await _hasEntries(id)) {
        throw const DomainException(
          'No se puede cambiar la moneda de una cuenta con movimientos.',
        );
      }
      if (input.kind.group != current.kind.group && await _hasEntries(id)) {
        throw const DomainException(
          'No se puede convertir una cuenta con movimientos en otro tipo '
          'de cuenta (p. ej. de dinero disponible a deuda).',
        );
      }
      if (!input.kind.supportsDebitCards && await _hasDebitCards(id)) {
        throw DomainException(
          'Esta cuenta tiene tarjetas débito: no puede pasar a ser '
          '${input.kind.label.toLowerCase()}. Archiva o elimina las tarjetas '
          'primero.',
        );
      }

      final changes = AccountTableCompanion(
        name: Value(name),
        kind: Value(input.kind),
        currencyCode: Value(input.currencyCode),
        openingBalance: Value(input.openingBalance.minor),
        openingDate: Value(input.openingDate),
        institution: Value(cleanOptional(input.institution)),
        lastDigits: Value(cleanLastDigits(input.lastDigits)),
        updatedAt: Value(DateTime.now()),
      );
      await (_db.update(_db.accountTable)..where((t) => t.id.equals(id))).write(
        switch (input.look) {
          null => changes,
          final look => changes.withLook(look),
        },
      );
    },
  );

  @override
  Future<void> setArchived(String id, {required bool archived}) async {
    await _get(id);
    await (_db.update(_db.accountTable)..where((t) => t.id.equals(id))).write(
      AccountTableCompanion(
        archivedAt: Value(archived ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  @override
  Future<void> deleteIfUnused(String id) => _db.transaction(() async {
    await _get(id);
    if (await _hasEntries(id)) {
      throw const DomainException(
        'Esta cuenta tiene movimientos: no se puede eliminar sin perder '
        'historial. Puedes archivarla.',
      );
    }
    final inRules = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM recurring_rules '
          'WHERE account_id = ?1 OR to_account_id = ?1) AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    if (inRules.read<bool>('used')) {
      throw const DomainException(
        'Esta cuenta se usa en un movimiento recurrente. Elimina o cambia '
        'esa regla primero, o archiva la cuenta.',
      );
    }
    if (await _hasDebitCards(id)) {
      throw const DomainException(
        'Esta cuenta tiene tarjetas débito. Elimínalas primero, o archiva la '
        'cuenta.',
      );
    }
    await (_db.delete(_db.accountTable)..where((t) => t.id.equals(id))).go();
  });

  Future<bool> _hasDebitCards(String accountId) async {
    final row = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM debit_cards WHERE account_id = ?) '
          'AS used',
          variables: [Variable.withString(accountId)],
        )
        .getSingle();
    return row.read<bool>('used');
  }

  void _checkInput(AccountInput input) {
    if (!AccountKind.userCreatable.contains(input.kind)) {
      throw DomainException(
        '${input.kind.label} todavía no se puede crear desde aquí.',
      );
    }
    if (input.openingBalance.currencyCode != input.currencyCode) {
      throw const DomainException(
        'El saldo inicial debe estar en la moneda de la cuenta.',
      );
    }
  }

  Future<AccountRow> _get(String id) async {
    final row = await (_db.select(
      _db.accountTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) throw const DomainException('La cuenta no existe.');
    return row;
  }

  Future<void> _checkUniqueName(String name, {String? exceptId}) async {
    final rows = await _db
        .customSelect(
          // Las deudas con personas son cuentas internas: su nombre es una
          // descripción y puede repetirse.
          'SELECT id FROM accounts WHERE lower(name) = lower(?) '
          'AND kind NOT IN (?, ?)',
          variables: [
            Variable.withString(name),
            Variable.withString(AccountKind.personReceivable.name),
            Variable.withString(AccountKind.personPayable.name),
          ],
        )
        .get();
    if (rows.any((r) => r.read<String>('id') != exceptId)) {
      throw DomainException('Ya existe una cuenta llamada "$name".');
    }
  }

  Future<bool> _hasEntries(String accountId) async {
    final row = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM entries WHERE account_id = ?) AS used',
          variables: [Variable.withString(accountId)],
        )
        .getSingle();
    return row.read<bool>('used');
  }

  Future<int> _maxSortOrder() async {
    final row = await _db
        .customSelect('SELECT COALESCE(MAX(sort_order), 0) AS m FROM accounts')
        .getSingle();
    return row.read<int>('m');
  }
}

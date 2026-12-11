import 'package:drift/drift.dart';

import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/accounts/debit_card.dart';
import '../../domain/ledger/ledger_rules.dart';
import '../database/app_database.dart';

/// Hace [change] en una transacción de base de datos y, si deja sin saldo
/// suficiente alguna cuenta de dinero disponible, lo deshace todo y lanza el
/// error de `LedgerRules.checkFunds` (D70).
///
/// Compara los saldos de antes y de después, en vez de mirar cada partida:
/// así vale igual para registrar, editar, eliminar o importar, sin importar
/// en qué orden se escriban las filas.
///
/// [debitCardId]: tarjeta débito con la que se paga, para nombrarla.
Future<T> guardFunds<T>(
  AppDatabase db,
  Future<T> Function() change, {
  String? debitCardId,
}) => db.transaction(() async {
  final before = {
    for (final a in await _availableBalances(db)) a.id: a.balance.minor,
  };
  final result = await change();
  for (final a in await _availableBalances(db)) {
    final previous = Money(before[a.id] ?? 0, a.balance.currencyCode);
    if (!LedgerRules.runsShort(before: previous, after: a.balance)) continue;
    LedgerRules.checkFunds(
      name: await _cardLabel(db, debitCardId, a.id) ?? '"${a.name}"',
      before: previous,
      after: a.balance,
    );
  }
  return result;
});

Future<List<({String id, String name, Money balance})>> _availableBalances(
  AppDatabase db,
) async {
  final kinds = [
    for (final k in AccountKind.values)
      if (k.group == AccountGroup.available) k.name,
  ];
  final rows = await db
      .customSelect(
        'SELECT a.id, a.name, a.currency_code, a.opening_balance + '
        '  COALESCE((SELECT SUM(e.amount) FROM entries e '
        '   JOIN transactions t ON t.id = e.transaction_id '
        '   WHERE e.account_id = a.id AND t.deleted_at IS NULL), 0) '
        '  AS balance '
        'FROM accounts a '
        'WHERE a.kind IN (${List.filled(kinds.length, '?').join(', ')})',
        variables: [for (final k in kinds) Variable.withString(k)],
      )
      .get();
  return [
    for (final r in rows)
      (
        id: r.read<String>('id'),
        name: r.read<String>('name'),
        balance: Money(r.read<int>('balance'), r.read<String>('currency_code')),
      ),
  ];
}

/// 'la tarjeta "Nombre ••1234"', si [cardId] es una tarjeta de la cuenta.
Future<String?> _cardLabel(
  AppDatabase db,
  String? cardId,
  String accountId,
) async {
  if (cardId == null) return null;
  final row =
      await (db.select(db.debitCardTable)
            ..where((c) => c.id.equals(cardId) & c.accountId.equals(accountId)))
          .getSingleOrNull();
  if (row == null) return null;
  return 'la tarjeta "${DebitCard.labelFor(row.name, row.lastDigits)}"';
}

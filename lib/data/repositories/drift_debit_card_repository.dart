import 'package:drift/drift.dart';

import '../../core/ids.dart';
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
            name: Value(clean.name),
            lastDigits: Value(clean.lastDigits),
            updatedAt: Value(DateTime.now()),
          ),
        );
      });

  @override
  Future<void> setArchived(String id, {required bool archived}) async {
    await _get(id);
    await (_db.update(_db.debitCardTable)..where((c) => c.id.equals(id))).write(
      DebitCardTableCompanion(
        archivedAt: Value(archived ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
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

  /// Usada por cualquier operación, incluso eliminada (se puede deshacer).
  Future<bool> _isUsed(String id) async {
    final row = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM transactions WHERE debit_card_id = ?) '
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

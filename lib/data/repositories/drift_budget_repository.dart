import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/budgets/budget.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';
import 'mappers.dart';

final class DriftBudgetRepository implements BudgetRepository {
  const DriftBudgetRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<Budget>> watchAll() => _db
      .select(_db.budgetTable)
      .watch()
      .map(
        (rows) => [
          for (final r in rows)
            Budget(
              id: r.id,
              categoryId: r.categoryId,
              limit: Money(r.limitAmount, r.currencyCode),
              alertPercent: r.alertPercent,
              since: LocalDate.fromDateTime(r.createdAt.toLocal()),
            ),
        ],
      );

  @override
  Future<String> create(BudgetInput input) => _db.transaction(() async {
    await _validate(input);
    final id = newId();
    await _db
        .into(_db.budgetTable)
        .insert(
          BudgetTableCompanion.insert(
            id: id,
            categoryId: input.categoryId,
            limitAmount: input.limit.minor,
            currencyCode: input.limit.currencyCode,
            alertPercent: Value(input.alertPercent),
          ),
        );
    return id;
  });

  @override
  Future<void> update(String id, BudgetInput input) =>
      _db.transaction(() async {
        await _validate(input, exceptId: id);
        final n =
            await (_db.update(
              _db.budgetTable,
            )..where((b) => b.id.equals(id))).write(
              BudgetTableCompanion(
                categoryId: Value(input.categoryId),
                limitAmount: Value(input.limit.minor),
                currencyCode: Value(input.limit.currencyCode),
                alertPercent: Value(input.alertPercent),
                updatedAt: Value(DateTime.now()),
              ),
            );
        if (n != 1) throw const DomainException('El presupuesto no existe.');
      });

  @override
  Future<void> delete(String id) =>
      (_db.delete(_db.budgetTable)..where((b) => b.id.equals(id))).go();

  Future<void> _validate(BudgetInput input, {String? exceptId}) async {
    final category = await (_db.select(
      _db.categoryTable,
    )..where((c) => c.id.equals(input.categoryId))).getSingleOrNull();
    BudgetRules.validate(input, category?.toDomain());
    final duplicate =
        await (_db.select(_db.budgetTable)..where(
              (b) =>
                  b.categoryId.equals(input.categoryId) &
                  b.currencyCode.equals(input.limit.currencyCode),
            ))
            .get();
    if (duplicate.any((b) => b.id != exceptId)) {
      throw DomainException(
        'Ya hay un presupuesto en ${input.limit.currencyCode} para '
        '"${category!.name}". Edita ese.',
      );
    }
  }
}

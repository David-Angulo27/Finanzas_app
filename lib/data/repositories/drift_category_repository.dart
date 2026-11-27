import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../domain/categories/category.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';
import 'mappers.dart';

final class DriftCategoryRepository implements CategoryRepository {
  const DriftCategoryRepository(this._db);

  final AppDatabase _db;

  @override
  Stream<List<Category>> watchAll() =>
      (_db.select(_db.categoryTable)..orderBy([
            (t) => OrderingTerm(expression: t.archivedAt.isNotNull()),
            (t) => OrderingTerm(expression: t.sortOrder),
            (t) => OrderingTerm(expression: t.name),
          ]))
          .watch()
          .map((rows) => [for (final r in rows) r.toDomain()]);

  @override
  Future<String> create(CategoryInput input) => _db.transaction(() async {
    final name = cleanName(input.name, what: 'categoría');
    final emoji = _cleanEmoji(input.emoji);
    await _checkUniqueName(name, input.kind);
    final id = newId();
    final maxOrder = await _db
        .customSelect(
          'SELECT COALESCE(MAX(sort_order), 0) AS m FROM categories',
        )
        .getSingle();
    await _db
        .into(_db.categoryTable)
        .insert(
          CategoryTableCompanion.insert(
            id: id,
            name: name,
            kind: input.kind,
            emoji: emoji,
            sortOrder: Value(maxOrder.read<int>('m') + 1),
          ),
        );
    return id;
  });

  @override
  Future<void> update(String id, CategoryInput input) =>
      _db.transaction(() async {
        final current = await _get(id);
        final name = cleanName(input.name, what: 'categoría');
        await _checkUniqueName(name, input.kind, exceptId: id);
        if (input.kind != current.kind && await _isUsed(id)) {
          throw const DomainException(
            'Esta categoría ya tiene movimientos: no se puede cambiar de '
            'ingreso a gasto (o al revés).',
          );
        }
        await (_db.update(
          _db.categoryTable,
        )..where((t) => t.id.equals(id))).write(
          CategoryTableCompanion(
            name: Value(name),
            kind: Value(input.kind),
            emoji: Value(_cleanEmoji(input.emoji)),
            updatedAt: Value(DateTime.now()),
          ),
        );
      });

  @override
  Future<void> setArchived(String id, {required bool archived}) async {
    await _get(id);
    await (_db.update(_db.categoryTable)..where((t) => t.id.equals(id))).write(
      CategoryTableCompanion(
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
        'Esta categoría tiene movimientos: no se puede eliminar sin romper '
        'el historial. Puedes desactivarla.',
      );
    }
    final inRules = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM recurring_rules WHERE category_id = ?) '
          'AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    if (inRules.read<bool>('used')) {
      throw const DomainException(
        'Esta categoría se usa en un movimiento recurrente. Cambia esa regla '
        'primero, o desactiva la categoría.',
      );
    }
    await (_db.delete(_db.categoryTable)..where((t) => t.id.equals(id))).go();
  });

  Future<CategoryRow> _get(String id) async {
    final row = await (_db.select(
      _db.categoryTable,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) throw const DomainException('La categoría no existe.');
    return row;
  }

  /// Incluye movimientos eliminados (pueden restaurarse con "Deshacer").
  Future<bool> _isUsed(String id) async {
    final row = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM transactions WHERE category_id = ?) '
          'AS used',
          variables: [Variable.withString(id)],
        )
        .getSingle();
    return row.read<bool>('used');
  }

  Future<void> _checkUniqueName(
    String name,
    CategoryKind kind, {
    String? exceptId,
  }) async {
    final rows = await _db
        .customSelect(
          'SELECT id FROM categories WHERE kind = ? AND lower(name) = lower(?)',
          variables: [
            Variable.withString(kind.name),
            Variable.withString(name),
          ],
        )
        .get();
    if (rows.any((r) => r.read<String>('id') != exceptId)) {
      throw DomainException(
        'Ya existe una categoría de ${kind.label.toLowerCase()} llamada '
        '"$name".',
      );
    }
  }

  static String _cleanEmoji(String raw) {
    final e = raw.trim();
    if (e.isEmpty) throw const DomainException('Elige un emoji.');
    return e;
  }
}

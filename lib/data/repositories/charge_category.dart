import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../domain/categories/category.dart';
import '../database/app_database.dart';

/// Categoría de gasto "Cuota de manejo" o "Intereses y comisiones". Si el
/// usuario la borró se vuelve a crear, y si la desactivó se reactiva: los
/// cargos de las tarjetas y los préstamos la necesitan.
Future<String> chargeCategoryId(AppDatabase db, String name) async {
  final row = await db
      .customSelect(
        'SELECT id, archived_at FROM categories '
        'WHERE kind = ? AND lower(name) = lower(?)',
        variables: [
          Variable.withString(CategoryKind.expense.name),
          Variable.withString(name),
        ],
      )
      .getSingleOrNull();
  if (row != null) {
    final id = row.read<String>('id');
    if (row.readNullable<String>('archived_at') != null) {
      await (db.update(db.categoryTable)..where((c) => c.id.equals(id))).write(
        const CategoryTableCompanion(archivedAt: Value(null)),
      );
    }
    return id;
  }
  final id = newId();
  await db
      .into(db.categoryTable)
      .insert(
        CategoryTableCompanion.insert(
          id: id,
          name: name,
          kind: CategoryKind.expense,
          emoji: DefaultCategories.expense
              .firstWhere((c) => c.$1 == name, orElse: () => (name, '💳'))
              .$2,
        ),
      );
  return id;
}

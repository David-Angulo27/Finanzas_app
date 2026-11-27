enum CategoryKind {
  income('Ingreso'),
  expense('Gasto');

  const CategoryKind(this.label);

  final String label;
}

final class Category {
  const Category({
    required this.id,
    required this.name,
    required this.kind,
    required this.emoji,
    this.isArchived = false,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final CategoryKind kind;
  final String emoji;
  final bool isArchived;
  final int sortOrder;
}

final class CategoryInput {
  const CategoryInput({
    required this.name,
    required this.kind,
    required this.emoji,
  });

  final String name;
  final CategoryKind kind;
  final String emoji;
}

/// Categorías iniciales. "Devolución" no está como ingreso a propósito: las
/// devoluciones se vincularán al gasto original (Fase 7) en lugar de contarse
/// como ingresos independientes.
abstract final class DefaultCategories {
  static const expense = <(String, String)>[
    ('Alimentación', '🍽️'),
    ('Transporte', '🚌'),
    ('Vivienda', '🏠'),
    ('Servicios', '💡'),
    ('Salud', '🩺'),
    ('Educación', '📚'),
    ('Entretenimiento', '🎬'),
    ('Compras', '🛍️'),
    ('Ahorro', '🐷'),
    ('Otros gastos', '📦'),
  ];

  static const income = <(String, String)>[
    ('Trabajo', '💼'),
    ('Familia', '👨‍👩‍👧'),
    ('Amigos', '🤝'),
    ('Empresa', '🏢'),
    ('Venta', '🏷️'),
    ('Regalo', '🎁'),
    ('Otros ingresos', '💰'),
  ];
}

abstract interface class CategoryRepository {
  Stream<List<Category>> watchAll();

  Future<String> create(CategoryInput input);

  /// El tipo (ingreso/gasto) no se puede cambiar si la categoría ya se usó.
  Future<void> update(String id, CategoryInput input);

  Future<void> setArchived(String id, {required bool archived});

  /// Solo elimina categorías sin movimientos. Con historial → archivar.
  Future<void> deleteIfUnused(String id);
}

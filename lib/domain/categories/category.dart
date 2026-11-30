import '../errors.dart';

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

  /// La usa la app para algo automático: no se le puede cambiar el nombre.
  bool get isProtected => CategoryRules.isProtected(name);
}

/// Reglas de las categorías propias del usuario.
abstract final class CategoryRules {
  // El analizador no conoce esta propiedad Unicode, pero Dart sí la acepta
  // (lo cubren las pruebas de `cleanEmoji`).
  static final _pictographic = RegExp(
    // ignore: valid_regexps
    r'\p{Extended_Pictographic}',
    unicode: true,
  );
  static final _regionalIndicator = RegExp(
    r'[\u{1F1E6}-\u{1F1FF}]',
    unicode: true,
  );
  static final _lettersDigitsOrSpaces = RegExp(
    r'[\p{L}\p{N}\s]',
    unicode: true,
  );

  /// El ícono es un solo emoji, escrito con el teclado o elegido de la
  /// lista. Cuenta como uno solo un emoji compuesto (familia 👨‍👩‍👧, unido
  /// con el carácter invisible de unión), con tono de piel (👍🏽) o una
  /// bandera (🇨🇴, dos letras regionales).
  static String cleanEmoji(String raw) {
    final e = raw.trim();
    if (e.isEmpty) throw const DomainException('Elige un ícono.');
    final pictures = _pictographic.allMatches(e).length;
    final joins = '‍'.allMatches(e).length;
    final regional = _regionalIndicator.allMatches(e).length;
    final count = pictures - joins + regional ~/ 2;
    if (_lettersDigitsOrSpaces.hasMatch(e) || count != 1 || regional.isOdd) {
      throw const DomainException('El ícono debe ser un solo emoji.');
    }
    return e;
  }

  /// "Cuota de manejo": los cobros automáticos de las tarjetas la buscan
  /// por su nombre. Si se renombrara, el siguiente cobro crearía otra con el
  /// nombre original y quedarían dos.
  static bool isProtected(String name) =>
      name.trim().toLowerCase() == DefaultCategories.cardFee.toLowerCase();

  /// A una categoría protegida se le puede cambiar el ícono, no el nombre
  /// ni el tipo (los cobros la buscan como gasto).
  static void checkEdit(Category current, CategoryInput next) {
    if (!current.isProtected) return;
    final renamed =
        next.name.trim().toLowerCase() != current.name.trim().toLowerCase();
    if (renamed || next.kind != current.kind) {
      final currentName = current.name;
      throw DomainException(
        'La app usa "${currentName.trim()}" para los cobros automáticos de '
        'las tarjetas: puedes cambiarle el ícono, pero no el nombre.',
      );
    }
  }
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
    (cardFee, '💳'),
    (interest, '🏦'),
    ('Otros gastos', '📦'),
  ];

  /// Usada por los cargos automáticos de cuota de manejo.
  static const cardFee = 'Cuota de manejo';

  /// Intereses y comisiones del banco: costo de financiarse, separado del
  /// capital de las compras.
  static const interest = 'Intereses y comisiones';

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

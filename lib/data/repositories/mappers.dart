import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/categories/category.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';

/// Conversión entre filas de Drift y modelos del dominio.
extension AccountRowMapper on AccountRow {
  Account toDomain() => Account(
    id: id,
    name: name,
    kind: kind,
    currencyCode: currencyCode,
    openingBalance: Money(openingBalance, currencyCode),
    openingDate: openingDate,
    institution: institution,
    isArchived: archivedAt != null,
    sortOrder: sortOrder,
  );
}

extension CategoryRowMapper on CategoryRow {
  Category toDomain() => Category(
    id: id,
    name: name,
    kind: kind,
    emoji: emoji,
    isArchived: archivedAt != null,
    sortOrder: sortOrder,
  );
}

/// Nombre limpio y no vacío.
String cleanName(String raw, {required String what}) {
  final name = raw.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (name.isEmpty) {
    throw DomainException('El nombre de la $what no puede estar vacío.');
  }
  return name;
}

String? cleanOptional(String? raw) {
  final s = raw?.trim();
  return (s == null || s.isEmpty) ? null : s;
}

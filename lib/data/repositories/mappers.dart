import 'package:drift/drift.dart' show Value;

import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/accounts/debit_card.dart';
import '../../domain/categories/category.dart';
import '../../domain/debts/debt.dart';
import '../../domain/errors.dart';
import '../../domain/institutions/account_look.dart';
import '../../domain/institutions/institution.dart';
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
    lastDigits: lastDigits,
    look: AccountLook(
      institutionId: institutionId,
      initials: initials,
      color: LookColor.parse(colorToken),
      network: CardNetwork.parse(networkId),
      institutionManual: institutionManual,
      colorManual: colorManual,
    ),
    isArchived: archivedAt != null,
    sortOrder: sortOrder,
  );
}

/// Columnas de cómo se ve una cuenta.
extension AccountLookColumns on AccountTableCompanion {
  AccountTableCompanion withLook(AccountLook look) => copyWith(
    institutionId: Value(look.institutionId),
    initials: Value(look.initials),
    colorToken: Value(look.color?.name),
    networkId: Value(look.network?.name),
    institutionManual: Value(look.institutionManual),
    colorManual: Value(look.colorManual),
  );
}

extension DebitCardRowMapper on DebitCardRow {
  DebitCard toDomain() => DebitCard(
    id: id,
    accountId: accountId,
    name: name,
    lastDigits: lastDigits,
    isArchived: archivedAt != null,
  );
}

extension PersonRowMapper on PersonRow {
  Person toDomain() =>
      Person(id: id, name: name, note: note, isArchived: archivedAt != null);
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

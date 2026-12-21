import 'package:drift/drift.dart';

import '../../domain/accounts/account.dart';
import '../../domain/errors.dart';
import '../database/app_database.dart';

/// Lanza un [DomainException] si otra cuenta (de dinero, tarjeta o préstamo)
/// ya se llama [name], sin distinguir mayúsculas. [exceptId] es la cuenta que
/// se está editando. [message] cambia el texto del error.
///
/// Las deudas con personas son cuentas internas: su nombre es una
/// descripción y puede repetirse.
Future<void> checkUniqueAccountName(
  AppDatabase db,
  String name, {
  String? exceptId,
  String? message,
}) async {
  final rows = await db
      .customSelect(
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
    throw DomainException(message ?? 'Ya existe una cuenta llamada "$name".');
  }
}

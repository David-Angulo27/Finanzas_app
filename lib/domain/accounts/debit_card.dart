import '../errors.dart';
import 'account.dart';

/// Tarjeta débito: un medio de pago de una cuenta bancaria o billetera.
///
/// NO es una cuenta: no tiene saldo propio. Pagar con ella descuenta del
/// saldo derivado de la cuenta vinculada; la tarjeta solo indica con qué se
/// pagó. Nunca se guarda el número completo: como mucho los últimos 4
/// dígitos, para distinguir tarjetas del mismo banco.
final class DebitCard {
  const DebitCard({
    required this.id,
    required this.accountId,
    required this.name,
    this.lastDigits,
    this.isArchived = false,
  });

  final String id;
  final String accountId;
  final String name;

  /// Últimos 4 dígitos (opcional).
  final String? lastDigits;
  final bool isArchived;

  /// Texto corto para listas: "Débito Bancolombia ••1234".
  String get label => labelFor(name, lastDigits);

  static String labelFor(String name, String? lastDigits) =>
      lastDigits == null ? name : '$name ••$lastDigits';
}

final class DebitCardInput {
  const DebitCardInput({
    required this.accountId,
    required this.name,
    this.lastDigits,
  });

  final String accountId;
  final String name;
  final String? lastDigits;
}

abstract final class DebitCardRules {
  static const maxNameLength = 40;

  static final _fourDigits = RegExp(r'^\d{4}$');

  /// Normaliza y valida. Devuelve el nombre y los dígitos limpios.
  ///
  /// [keepsArchivedAccount]: al editar una tarjeta sin cambiarle la cuenta,
  /// se permite aunque esa cuenta ya esté archivada.
  static ({String name, String? lastDigits}) validate(
    DebitCardInput input,
    Account? account, {
    bool keepsArchivedAccount = false,
  }) {
    final name = input.name.trim();
    if (name.isEmpty) {
      throw const DomainException('Ponle un nombre a la tarjeta.');
    }
    if (name.length > maxNameLength) {
      throw const DomainException(
        'El nombre de la tarjeta admite hasta $maxNameLength caracteres.',
      );
    }
    final digits = input.lastDigits?.trim();
    final lastDigits = digits == null || digits.isEmpty ? null : digits;
    if (lastDigits != null && !_fourDigits.hasMatch(lastDigits)) {
      throw const DomainException(
        'Escribe solo los últimos 4 dígitos de la tarjeta (nunca el número '
        'completo).',
      );
    }
    if (account == null) {
      throw const DomainException('Selecciona la cuenta de la tarjeta.');
    }
    if (!account.kind.supportsDebitCards) {
      throw DomainException(
        '"${account.name}" es ${account.kind.label.toLowerCase()}: las '
        'tarjetas débito se vinculan a cuentas bancarias o billeteras.',
      );
    }
    if (account.isArchived && !keepsArchivedAccount) {
      throw DomainException(
        'La cuenta "${account.name}" está archivada. Reactívala para '
        'agregarle tarjetas.',
      );
    }
    return (name: name, lastDigits: lastDigits);
  }
}

abstract interface class DebitCardRepository {
  /// Todas las tarjetas débito (activas y archivadas), observadas en vivo.
  Stream<List<DebitCard>> watchAll();

  Future<String> create(DebitCardInput input);

  /// No permite cambiar la cuenta si la tarjeta ya se usó: esos pagos
  /// quedarían vinculados a una cuenta distinta de la que los pagó.
  Future<void> update(String id, DebitCardInput input);

  /// Archivar conserva los movimientos; deja de ofrecerse para pagos nuevos.
  Future<void> setArchived(String id, {required bool archived});

  /// Solo elimina tarjetas que nunca se usaron. Usadas → archivar.
  Future<void> deleteIfUnused(String id);
}

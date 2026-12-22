import '../errors.dart';
import 'account.dart';

/// Tipos de llave de Bre-B, el sistema de pagos inmediatos de Colombia (D96).
enum PaymentKeyType {
  phone('Celular'),
  document('Documento de identidad'),
  email('Correo'),
  alias('Alfanumérica (@)');

  const PaymentKeyType(this.label);

  final String label;

  static PaymentKeyType? parse(String? name) => values.asNameMap()[name];
}

/// Una llave Bre-B de una cuenta. Sirve para *recibir* dinero: no permite
/// sacar ni mover nada, y no es una clave. Solo se guarda en el teléfono (y
/// en las copias cifradas); no se lee de los SMS ni sale en lo que se
/// comparte.
final class PaymentKey {
  const PaymentKey._(this.type, this.value);

  /// Limpia y valida lo que escribió la persona. Lanza [DomainException] con
  /// un mensaje para ella si no tiene el formato de su tipo.
  factory PaymentKey.parse(PaymentKeyType type, String input) {
    final raw = input.trim();
    if (raw.isEmpty) {
      throw const DomainException('Escribe la llave o déjala vacía.');
    }
    switch (type) {
      case PaymentKeyType.phone:
        var digits = raw.replaceAll(_separators, '');
        if (digits.startsWith('+57')) digits = digits.substring(3);
        if (digits.length == 12 && digits.startsWith('57')) {
          digits = digits.substring(2);
        }
        if (!RegExp(r'^3\d{9}$').hasMatch(digits)) {
          throw const DomainException(
            'El celular debe tener 10 dígitos y empezar por 3.',
          );
        }
        return PaymentKey._(type, digits);
      case PaymentKeyType.document:
        final digits = raw.replaceAll(_separators, '').replaceAll('.', '');
        if (!RegExp(r'^\d{4,15}$').hasMatch(digits)) {
          throw const DomainException(
            'Escribe solo los números del documento.',
          );
        }
        return PaymentKey._(type, digits);
      case PaymentKeyType.email:
        final email = raw.toLowerCase();
        if (email.length > 100 ||
            !RegExp(r'^[^@\s]+@[^@\s]+\.[a-z]{2,}$').hasMatch(email)) {
          throw const DomainException('Revisa el correo.');
        }
        return PaymentKey._(type, email);
      case PaymentKeyType.alias:
        final alias = raw.startsWith('@') ? raw : '@$raw';
        if (!RegExp(r'^@[A-Za-z0-9._-]{2,30}$').hasMatch(alias)) {
          throw const DomainException(
            'La llave alfanumérica tiene letras y números después de la @, '
            'sin espacios.',
          );
        }
        return PaymentKey._(type, alias);
    }
  }

  /// La que ya estaba guardada (ya validada al guardarla). `null` si falta
  /// el tipo o el valor, o el tipo ya no existe.
  static PaymentKey? stored(String? type, String? value) {
    final t = PaymentKeyType.parse(type);
    if (t == null || value == null || value.isEmpty) return null;
    return PaymentKey._(t, value);
  }

  static final _separators = RegExp(r'[\s()\-]');

  final PaymentKeyType type;
  final String value;

  /// Solo las cuentas en pesos colombianos que reciben transferencias:
  /// bancos y billeteras, no el efectivo ni las tarjetas de crédito.
  static bool allowedFor(AccountKind kind, String currencyCode) =>
      currencyCode == 'COP' &&
      const {
        AccountKind.bank,
        AccountKind.savings,
        AccountKind.checking,
        AccountKind.wallet,
      }.contains(kind);

  /// Como se muestra en las pantallas, sin dejarla completa a la vista: el
  /// celular y el documento, solo los últimos 4; el correo, su inicial y el
  /// dominio. La alfanumérica la eligió para compartirla y se ve entera.
  String get masked => switch (type) {
    PaymentKeyType.phone ||
    PaymentKeyType.document => '•••• ${value.substring(value.length - 4)}',
    PaymentKeyType.email => () {
      final at = value.indexOf('@');
      return '${value[0]}•••${value.substring(at)}';
    }(),
    PaymentKeyType.alias => value,
  };

  @override
  bool operator ==(Object other) =>
      other is PaymentKey && other.type == type && other.value == value;

  @override
  int get hashCode => Object.hash(type, value);
}

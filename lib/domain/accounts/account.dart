import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../errors.dart';
import '../institutions/account_look.dart';
import '../institutions/institution.dart';
import 'payment_key.dart';

/// A qué grupo pertenece el saldo de una cuenta en el resumen financiero.
enum AccountGroup {
  /// Dinero que realmente es del usuario (efectivo, bancos, billeteras).
  available,

  /// Dinero que el usuario debe (tarjetas, préstamos, deudas con personas).
  debt,

  /// Dinero que le deben al usuario.
  receivable,
}

/// Subgrupo del dinero disponible que se muestra por separado en Inicio.
enum MoneyBucket {
  banks('Bancos'),
  wallets('Billeteras'),
  cash('Efectivo');

  const MoneyBucket(this.label);

  final String label;
}

/// Tipo de cuenta. Se guarda por nombre en la base de datos.
///
/// Las tarjetas (Fase 3) y las deudas con personas (Fase 7) se crean desde
/// sus propias pantallas, no desde la de cuentas.
enum AccountKind {
  cash('Efectivo', AccountGroup.available),
  bank('Cuenta bancaria', AccountGroup.available),
  savings('Cuenta de ahorros', AccountGroup.available),
  checking('Cuenta corriente', AccountGroup.available),
  wallet('Billetera digital', AccountGroup.available),
  creditCard('Tarjeta de crédito', AccountGroup.debt),
  personPayable('Dinero que debo', AccountGroup.debt),
  personReceivable('Dinero que me deben', AccountGroup.receivable),

  /// Préstamo de un banco (D68): su saldo es lo que se debe, en negativo.
  bankLoan('Préstamo', AccountGroup.debt);

  const AccountKind(this.label, this.group);

  final String label;
  final AccountGroup group;

  /// Tipos que se pueden crear en la pantalla de cuentas (Fase 2).
  static const userCreatable = [cash, bank, savings, checking, wallet];

  /// Subgrupo del disponible (`null` si no es dinero disponible).
  MoneyBucket? get bucket => switch (this) {
    cash => MoneyBucket.cash,
    bank || savings || checking => MoneyBucket.banks,
    wallet => MoneyBucket.wallets,
    creditCard || personPayable || personReceivable || bankLoan => null,
  };

  /// Cuentas que pueden tener tarjetas débito.
  bool get supportsDebitCards => bucket == MoneyBucket.banks || this == wallet;

  /// Deuda con una persona (Fase 7): cada deuda es una cuenta interna que no
  /// aparece en la lista de cuentas, sino en "Personas y deudas".
  bool get isPersonDebt => this == personPayable || this == personReceivable;

  /// Deuda con un banco: el extracto la muestra como un número positivo.
  bool get isBankDebt => this == creditCard || this == bankLoan;

  /// No se elige para pagar ni recibir, ni sale en la lista de cuentas:
  /// tiene su propia pantalla.
  bool get isInternal => isPersonDebt || this == bankLoan;
}

final class Account {
  const Account({
    required this.id,
    required this.name,
    required this.kind,
    required this.currencyCode,
    required this.openingBalance,
    required this.openingDate,
    this.institution,
    this.lastDigits,
    this.paymentKey,
    this.look = const AccountLook(),
    this.isArchived = false,
    this.sortOrder = 0,
  });

  final String id;
  final String name;
  final AccountKind kind;
  final String currencyCode;

  /// Saldo al empezar a usar la app. El saldo actual NUNCA se guarda: se
  /// calcula como saldo inicial + partidas.
  final Money openingBalance;
  final LocalDate openingDate;

  /// Banco o entidad (opcional). Nunca se guarda el número de cuenta.
  final String? institution;

  /// Últimos 4 dígitos (opcional), para reconocerla en un SMS.
  final String? lastDigits;

  /// Llave Bre-B (opcional, D96), para recibir dinero en esta cuenta.
  final PaymentKey? paymentKey;

  /// Entidad, iniciales y color con los que se muestra (D63).
  final AccountLook look;
  final bool isArchived;
  final int sortOrder;

  AccountGroup get group => kind.group;

  /// Color con el que se muestra.
  LookColor get color =>
      look.color ??
      (kind == AccountKind.cash
          ? AccountLook.cashColor
          : AccountLook.defaultColor);
}

/// Cuenta junto con su saldo actual calculado.
final class AccountBalance {
  const AccountBalance(this.account, this.balance);

  final Account account;
  final Money balance;
}

/// Datos para crear o modificar una cuenta.
final class AccountInput {
  const AccountInput({
    required this.name,
    required this.kind,
    required this.currencyCode,
    required this.openingBalance,
    required this.openingDate,
    this.institution,
    this.lastDigits,
    this.paymentKey,
    this.look,
  });

  final String name;
  final AccountKind kind;
  final String currencyCode;
  final Money openingBalance;
  final LocalDate openingDate;
  final String? institution;
  final String? lastDigits;

  /// Llave Bre-B (D96); `null` = sin llave (al editar, la quita).
  final PaymentKey? paymentKey;

  /// `null` = al crear, el que corresponda al nombre; al editar, el que ya
  /// tenía.
  final AccountLook? look;
}

/// Los últimos 4 dígitos de una cuenta o tarjeta, limpios; `null` si no se
/// escribieron. Nunca se acepta el número completo.
String? cleanLastDigits(String? raw) {
  final digits = raw?.trim() ?? '';
  if (digits.isEmpty) return null;
  if (!RegExp(r'^\d{4}$').hasMatch(digits)) {
    throw const DomainException(
      'Escribe solo los últimos 4 dígitos (nunca el número completo).',
    );
  }
  return digits;
}

abstract interface class AccountRepository {
  /// Todas las cuentas (activas y archivadas) con su saldo, observadas en vivo.
  Stream<List<AccountBalance>> watchBalances();

  Future<String> create(AccountInput input);

  /// No permite cambiar la moneda si la cuenta ya tiene movimientos: los
  /// importes registrados quedarían en una moneda equivocada.
  Future<void> update(String id, AccountInput input);

  /// Archivar conserva todo el historial; la cuenta deja de ofrecerse para
  /// nuevos movimientos.
  Future<void> setArchived(String id, {required bool archived});

  /// Solo elimina cuentas sin movimientos. Con historial → archivar.
  Future<void> deleteIfUnused(String id);
}

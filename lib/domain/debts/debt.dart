import '../../core/local_date.dart';
import '../../core/money/exchange_rate.dart';
import '../../core/money/money.dart';
import '../accounts/account.dart';
import '../errors.dart';

/// Persona con la que hay deudas o gastos compartidos.
final class Person {
  const Person({
    required this.id,
    required this.name,
    this.note,
    this.isArchived = false,
  });

  final String id;
  final String name;
  final String? note;
  final bool isArchived;
}

final class PersonInput {
  const PersonInput({required this.name, this.note});

  final String name;
  final String? note;
}

/// Sentido de una deuda.
enum DebtDirection {
  /// La persona me debe (por cobrar).
  owedToMe('Me debe', AccountKind.personReceivable),

  /// Yo le debo a la persona.
  iOwe('Le debo', AccountKind.personPayable);

  const DebtDirection(this.label, this.kind);

  final String label;

  /// Tipo de la cuenta interna que representa la deuda.
  final AccountKind kind;

  static DebtDirection of(AccountKind kind) => switch (kind) {
    AccountKind.personReceivable => owedToMe,
    AccountKind.personPayable => iOwe,
    _ => throw ArgumentError('$kind no es una deuda con una persona'),
  };
}

/// Una deuda con una persona. Es una cuenta interna: lo pendiente es su saldo
/// derivado (saldo inicial + préstamos − pagos), nunca un número guardado.
final class Debt {
  const Debt({
    required this.account,
    required this.person,
    required this.balance,
    required this.paid,
    this.dueDate,
  });

  /// Cuenta interna (`personReceivable` o `personPayable`). Su nombre es la
  /// descripción de la deuda.
  final Account account;
  final Person person;

  /// Saldo con signo de la cuenta (positivo si me deben, negativo si debo).
  final Money balance;

  /// Total pagado hasta ahora (positivo).
  final Money paid;
  final LocalDate? dueDate;

  String get id => account.id;
  String get description => account.name;
  DebtDirection get direction => DebtDirection.of(account.kind);

  /// Lo que falta por pagar (positivo).
  Money get pending => direction == DebtDirection.owedToMe ? balance : -balance;

  /// Importe total de la deuda: lo pendiente más lo pagado.
  Money get total => pending + paid;

  bool get isSettled => !pending.isPositive;

  /// Sin préstamo ni saldo inicial activos (p. ej. se eliminó el
  /// movimiento que la originó): no se muestra.
  bool get isEmpty => total.isZero;

  bool isOverdue(LocalDate today) =>
      !isSettled && dueDate != null && dueDate!.isBefore(today);
}

/// Datos para crear una deuda.
final class DebtInput {
  const DebtInput({
    required this.personId,
    required this.direction,
    required this.amount,
    required this.date,
    required this.description,
    this.dueDate,
    this.accountId,
    this.moved,
  });

  final String personId;
  final DebtDirection direction;

  /// Importe prestado (positivo).
  final Money amount;
  final LocalDate date;
  final String description;
  final LocalDate? dueDate;

  /// Cuenta de la que salió (me deben) o a la que entró (debo) el dinero. Si
  /// es `null`, la deuda ya existía y no se mueve dinero ahora.
  final String? accountId;

  /// Si la cuenta está en otra moneda que la deuda: lo que salió o entró de
  /// ella, y la tasa.
  final ({Money amount, ExchangeRate rate})? moved;
}

/// Cambios de una deuda existente. El importe se corrige editando el
/// préstamo (movimiento) o, si la deuda ya existía, su [initialAmount].
final class DebtEditInput {
  const DebtEditInput({
    required this.personId,
    required this.description,
    required this.initialAmount,
    this.dueDate,
  });

  final String personId;
  final String description;

  /// Lo que ya se debía sin movimiento de dinero (saldo inicial, positivo o
  /// cero).
  final Money initialAmount;
  final LocalDate? dueDate;
}

/// Totales de una persona en una moneda.
final class PersonBalance {
  const PersonBalance({
    required this.currencyCode,
    required this.owedToMe,
    required this.iOwe,
  });

  final String currencyCode;

  /// Lo que la persona me debe (pendiente).
  final Money owedToMe;

  /// Lo que yo le debo (pendiente).
  final Money iOwe;

  /// Positivo: me debe en neto; negativo: le debo en neto.
  Money get net => owedToMe - iOwe;
}

abstract final class DebtRules {
  static const maxDescription = 60;

  static void validate(DebtInput input) {
    if (!input.amount.isPositive) {
      throw const DomainException('El importe debe ser mayor que cero.');
    }
    _description(input.description);
    if (input.dueDate case final due? when due.isBefore(input.date)) {
      throw const DomainException(
        'El vencimiento no puede ser anterior a la fecha de la deuda.',
      );
    }
  }

  static void validateEdit(DebtEditInput input, {required LocalDate date}) {
    if (input.initialAmount.isNegative) {
      throw const DomainException('El importe inicial no puede ser negativo.');
    }
    _description(input.description);
    if (input.dueDate case final due? when due.isBefore(date)) {
      throw const DomainException(
        'El vencimiento no puede ser anterior a la fecha de la deuda.',
      );
    }
  }

  static void _description(String text) {
    final t = text.trim();
    if (t.isEmpty) {
      throw const DomainException(
        'Escribe una descripción (p. ej. "Préstamo para el arriendo").',
      );
    }
    if (t.length > maxDescription) {
      throw const DomainException(
        'La descripción admite máximo $maxDescription caracteres.',
      );
    }
  }

  /// Saldo inicial de la cuenta interna para [amount] en [direction].
  static Money openingBalance(DebtDirection direction, Money amount) =>
      direction == DebtDirection.owedToMe ? amount : -amount;

  /// Totales de todas las deudas, por moneda (solo lo pendiente).
  static List<PersonBalance> totals(Iterable<Debt> debts) {
    final acc = <String, (Money, Money)>{};
    for (final d in debts) {
      final code = d.account.currencyCode;
      final (owed, owe) = acc[code] ?? (Money.zero(code), Money.zero(code));
      acc[code] = d.direction == DebtDirection.owedToMe
          ? (owed + d.pending, owe)
          : (owed, owe + d.pending);
    }
    return [
      for (final MapEntry(key: code, value: (owed, owe)) in acc.entries)
        PersonBalance(currencyCode: code, owedToMe: owed, iOwe: owe),
    ];
  }

  /// Totales por persona y moneda, solo de lo pendiente. Nunca se suman
  /// monedas distintas.
  static Map<String, List<PersonBalance>> byPerson(Iterable<Debt> debts) {
    final acc = <String, Map<String, (Money, Money)>>{};
    for (final d in debts) {
      final code = d.account.currencyCode;
      final perCurrency = acc.putIfAbsent(d.person.id, () => {});
      final (owed, owe) =
          perCurrency[code] ?? (Money.zero(code), Money.zero(code));
      perCurrency[code] = d.direction == DebtDirection.owedToMe
          ? (owed + d.pending, owe)
          : (owed, owe + d.pending);
    }
    return {
      for (final MapEntry(key: person, value: perCurrency) in acc.entries)
        person: [
          for (final MapEntry(key: code, value: (owed, owe))
              in perCurrency.entries)
            PersonBalance(currencyCode: code, owedToMe: owed, iOwe: owe),
        ],
    };
  }
}

abstract interface class DebtRepository {
  Stream<List<Person>> watchPeople();
  Future<String> createPerson(PersonInput input);
  Future<void> updatePerson(String id, PersonInput input);
  Future<void> setPersonArchived(String id, {required bool archived});

  /// Solo si la persona no tiene deudas ni gastos compartidos.
  Future<void> deletePersonIfUnused(String id);

  /// Todas las deudas (pendientes y saldadas).
  Stream<List<Debt>> watchDebts();

  /// Crea la deuda y, si se indicó una cuenta, el préstamo que mueve el
  /// dinero. Todo en una transacción.
  Future<String> createDebt(DebtInput input);

  Future<void> updateDebt(String id, DebtEditInput input);

  /// Solo si la deuda nunca tuvo movimientos (si los tuvo, se eliminan los
  /// movimientos y deja de mostrarse).
  Future<void> deleteDebtIfUnused(String id);
}

abstract final class SharedExpenseRules {
  /// Reparte [total] en [count] partes iguales, en unidades visibles de la
  /// moneda (pesos enteros en COP). Lo que no se puede repartir por igual va
  /// a la parte [first] (normalmente quien pagó) y siguientes: la suma
  /// siempre es exactamente el total: $200.000 / 3 = 66.667 + 66.667 +
  /// 66.666.
  static List<Money> splitEqually(Money total, int count, {int first = 0}) {
    if (count < 1) {
      throw const DomainException('Elige al menos una persona.');
    }
    if (total.isNegative) {
      throw const DomainException('El total no puede ser negativo.');
    }
    final code = total.currencyCode;
    final unit = total.currency.visibleUnit;
    final units = total.minor ~/ unit;
    final cents = total.minor % unit;
    final base = units ~/ count;
    final extra = units % count;
    final shares = List<int>.filled(count, base * unit);
    for (var i = 0; i < extra; i++) {
      shares[(first + i) % count] += unit;
    }
    shares[first % count] += cents;
    return [for (final s in shares) Money(s, code)];
  }
}

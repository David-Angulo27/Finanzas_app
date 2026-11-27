import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../errors.dart';

/// Tipo de operación. Se guarda por nombre en la base de datos.
///
/// compra ≠ cuota de manejo ≠ pago de tarjeta: cada uno es un tipo distinto
/// con reglas propias en `LedgerRules`. Fases siguientes añadirán devolución,
/// ajuste, etc.
enum TransactionType {
  income('Ingreso'),
  expense('Gasto'),
  transfer('Transferencia'),

  /// Pago de la deuda de una tarjeta desde una cuenta. NO es un gasto: el
  /// gasto se registró al comprar.
  cardPayment('Pago de tarjeta'),

  /// Cargo de la tarjeta que no es una compra: cuota de manejo, intereses,
  /// comisiones. Sí es un gasto y aumenta la deuda.
  cardFee('Cargo de tarjeta');

  const TransactionType(this.label);

  final String label;
}

/// Partida: el efecto de una operación sobre una cuenta.
final class Entry {
  const Entry({required this.accountId, required this.amount});

  final String accountId;

  /// Con signo: positivo aumenta el saldo de la cuenta, negativo lo reduce.
  final Money amount;
}

/// Lo que el usuario quiere registrar. `LedgerRules` lo valida y lo convierte
/// en partidas; nunca se escriben partidas "a mano" desde la interfaz.
sealed class TransactionDraft {
  const TransactionDraft({
    required this.date,
    required this.amount,
    this.description,
    this.debitCardId,
  });

  final LocalDate date;

  /// Importe positivo; el signo de cada partida lo decide el tipo.
  final Money amount;
  final String? description;

  /// Tarjeta débito con la que se pagó (gasto, transferencia o pago de
  /// tarjeta). Debe pertenecer a la cuenta de origen; no cambia el cálculo
  /// del saldo, solo indica el medio de pago.
  final String? debitCardId;

  TransactionType get type;
}

final class IncomeDraft extends TransactionDraft {
  const IncomeDraft({
    required super.date,
    required super.amount,
    required this.accountId,
    required this.categoryId,
    super.description,
  });

  final String accountId;
  final String categoryId;

  @override
  TransactionType get type => TransactionType.income;
}

final class ExpenseDraft extends TransactionDraft {
  const ExpenseDraft({
    required super.date,
    required super.amount,
    required this.accountId,
    required this.categoryId,
    super.description,
    super.debitCardId,
    this.installments = 1,
  });

  /// Cuenta que paga: efectivo/banco (reduce disponible) o tarjeta de crédito
  /// (aumenta la deuda, no toca el disponible).
  final String accountId;
  final String categoryId;

  /// Número de cuotas (solo con tarjeta). Con más de 1 se crea un plan de
  /// cuotas; la deuda aumenta por el total desde el día de la compra.
  final int installments;

  @override
  TransactionType get type => TransactionType.expense;
}

final class TransferDraft extends TransactionDraft {
  const TransferDraft({
    required super.date,
    required super.amount,
    required this.fromAccountId,
    required this.toAccountId,
    super.description,
    super.debitCardId,
  });

  final String fromAccountId;
  final String toAccountId;

  @override
  TransactionType get type => TransactionType.transfer;
}

final class CardPaymentDraft extends TransactionDraft {
  const CardPaymentDraft({
    required super.date,
    required super.amount,
    required this.fromAccountId,
    required this.cardId,
    super.description,
    super.debitCardId,
  });

  final String fromAccountId;
  final String cardId;

  @override
  TransactionType get type => TransactionType.cardPayment;
}

final class CardFeeDraft extends TransactionDraft {
  const CardFeeDraft({
    required super.date,
    required super.amount,
    required this.cardId,
    required this.categoryId,
    super.description,
  });

  final String cardId;
  final String categoryId;

  @override
  TransactionType get type => TransactionType.cardFee;
}

/// Operación registrada, lista para mostrarse (incluye nombres resueltos).
final class TransactionView {
  const TransactionView({
    required this.id,
    required this.type,
    required this.date,
    required this.lines,
    this.description,
    this.categoryId,
    this.categoryName,
    this.categoryEmoji,
    this.installmentCount,
    this.debitCardId,
    this.debitCardLabel,
    this.recurringRuleId,
  });

  final String id;
  final TransactionType type;
  final LocalDate date;
  final String? description;
  final String? categoryId;
  final String? categoryName;
  final String? categoryEmoji;
  final List<TransactionLine> lines;

  /// Número de cuotas si es una compra a cuotas.
  final int? installmentCount;

  /// Tarjeta débito con la que se pagó, si se indicó.
  final String? debitCardId;
  final String? debitCardLabel;

  /// Regla recurrente que generó el movimiento, si la hay.
  final String? recurringRuleId;

  String get currencyCode => lines.first.amount.currencyCode;

  /// Cuenta "principal" del movimiento: la que paga en gastos y cargos, la
  /// que recibe en ingresos, la de origen en transferencias y pagos.
  TransactionLine get mainLine => switch (type) {
    TransactionType.income => destination ?? lines.first,
    _ => source ?? lines.first,
  };

  /// "Pagado con …" / "Recibido en …": de dónde salió o a dónde llegó el
  /// dinero. Con tarjeta débito se nombra la tarjeta.
  String get moneyTrail => switch (type) {
    TransactionType.income => 'Recibido en ${mainLine.accountName}',
    TransactionType.transfer || TransactionType.cardPayment =>
      '${debitCardLabel ?? source?.accountName ?? '?'} → '
          '${destination?.accountName ?? '?'}',
    _ => 'Pagado con ${debitCardLabel ?? mainLine.accountName}',
  };

  /// Efecto en ingresos/gastos: suma de partidas (0 en transferencias).
  Money get effect => lines.map((l) => l.amount).reduce((a, b) => a + b);

  /// Importe positivo de la operación, tal como lo escribió el usuario.
  Money get amount => switch (type) {
    TransactionType.transfer || TransactionType.cardPayment =>
      lines.firstWhere((l) => l.amount.isPositive).amount,
    _ => effect.abs(),
  };

  TransactionLine? get source =>
      lines.where((l) => l.amount.isNegative).firstOrNull;
  TransactionLine? get destination =>
      lines.where((l) => l.amount.isPositive).firstOrNull;

  /// Reconstruye el borrador para poder editar la operación.
  TransactionDraft toDraft() => switch (type) {
    TransactionType.income => IncomeDraft(
      date: date,
      amount: amount,
      accountId: destination!.accountId,
      categoryId: categoryId!,
      description: description,
    ),
    TransactionType.expense => ExpenseDraft(
      date: date,
      amount: amount,
      accountId: source!.accountId,
      categoryId: categoryId!,
      description: description,
      debitCardId: debitCardId,
      installments: installmentCount ?? 1,
    ),
    TransactionType.transfer => TransferDraft(
      date: date,
      amount: amount,
      fromAccountId: source!.accountId,
      toAccountId: destination!.accountId,
      description: description,
      debitCardId: debitCardId,
    ),
    TransactionType.cardPayment => CardPaymentDraft(
      date: date,
      amount: amount,
      fromAccountId: source!.accountId,
      cardId: destination!.accountId,
      description: description,
      debitCardId: debitCardId,
    ),
    TransactionType.cardFee => CardFeeDraft(
      date: date,
      amount: amount,
      cardId: source!.accountId,
      categoryId: categoryId!,
      description: description,
    ),
  };
}

final class TransactionLine {
  const TransactionLine({
    required this.accountId,
    required this.accountName,
    required this.amount,
    this.isCreditCard = false,
  });

  final String accountId;
  final String accountName;
  final Money amount;

  /// ¿La cuenta es una tarjeta de crédito?
  final bool isCreditCard;
}

abstract interface class LedgerRepository {
  /// Movimientos no eliminados, del más reciente al más antiguo.
  Stream<List<TransactionView>> watchTransactions();

  Future<String> record(TransactionDraft draft);

  /// Valida un borrador con las cuentas y categorías actuales, sin guardar.
  Future<void> validate(TransactionDraft draft);

  /// Reemplaza la operación completa (tipo, importe, cuentas…) en una sola
  /// transacción de base de datos. Los saldos se recalculan solos porque se
  /// derivan de las partidas.
  Future<void> update(String id, TransactionDraft draft);

  /// Borrado lógico: deja de contar en saldos, pero puede deshacerse.
  Future<void> delete(String id);

  Future<void> undoDelete(String id);
}

/// Edición rápida y edición directa en la tabla: el mismo borrador con un
/// dato cambiado. Lo demás (cuentas, tarjeta, cuotas) se conserva, y las
/// reglas lo validan igual que una edición completa.
extension TransactionDraftQuickEdit on TransactionDraft {
  /// [description] vacía la quita.
  TransactionDraft withChanges({
    Money? amount,
    LocalDate? date,
    String? categoryId,
    String? description,
  }) {
    final a = amount ?? this.amount;
    final d = date ?? this.date;
    final text = description ?? this.description;
    return switch (this) {
      IncomeDraft(:final accountId, categoryId: final c) => IncomeDraft(
        date: d,
        amount: a,
        accountId: accountId,
        categoryId: categoryId ?? c,
        description: text,
      ),
      ExpenseDraft(
        :final accountId,
        categoryId: final c,
        :final installments,
      ) =>
        ExpenseDraft(
          date: d,
          amount: a,
          accountId: accountId,
          categoryId: categoryId ?? c,
          description: text,
          debitCardId: debitCardId,
          installments: installments,
        ),
      TransferDraft(:final fromAccountId, :final toAccountId) => TransferDraft(
        date: d,
        amount: a,
        fromAccountId: fromAccountId,
        toAccountId: toAccountId,
        description: text,
        debitCardId: debitCardId,
      ),
      CardPaymentDraft(:final fromAccountId, :final cardId) => CardPaymentDraft(
        date: d,
        amount: a,
        fromAccountId: fromAccountId,
        cardId: cardId,
        description: text,
        debitCardId: debitCardId,
      ),
      CardFeeDraft(:final cardId, categoryId: final c) => CardFeeDraft(
        date: d,
        amount: a,
        cardId: cardId,
        categoryId: categoryId ?? c,
        description: text,
      ),
    };
  }

  /// Cambia la cuenta principal (la que paga, recibe u origina) y, con ella,
  /// la tarjeta débito: [debitCardId] debe ser de [accountId] (o `null`).
  /// Elegir una tarjeta de crédito en un gasto es "pagar con esa tarjeta".
  TransactionDraft withPaymentMethod({
    required String accountId,
    String? debitCardId,
  }) => switch (this) {
    IncomeDraft(:final categoryId) => IncomeDraft(
      date: date,
      amount: amount,
      accountId: accountId,
      categoryId: categoryId,
      description: description,
    ),
    ExpenseDraft(:final categoryId, :final installments) => ExpenseDraft(
      date: date,
      amount: amount,
      accountId: accountId,
      categoryId: categoryId,
      description: description,
      debitCardId: debitCardId,
      installments: installments,
    ),
    TransferDraft(:final toAccountId) => TransferDraft(
      date: date,
      amount: amount,
      fromAccountId: accountId,
      toAccountId: toAccountId,
      description: description,
      debitCardId: debitCardId,
    ),
    CardPaymentDraft(:final cardId) => CardPaymentDraft(
      date: date,
      amount: amount,
      fromAccountId: accountId,
      cardId: cardId,
      description: description,
      debitCardId: debitCardId,
    ),
    CardFeeDraft(:final categoryId) => CardFeeDraft(
      date: date,
      amount: amount,
      cardId: accountId,
      categoryId: categoryId,
      description: description,
    ),
  };

  /// Cambia gasto ↔ ingreso (con la categoría del tipo nuevo). Los demás
  /// cambios de tipo necesitan otros datos (cuenta de destino, tarjeta…) y
  /// se hacen con la edición completa.
  TransactionDraft withType(
    TransactionType type, {
    required String categoryId,
  }) {
    final accountId = switch (this) {
      IncomeDraft(:final accountId) ||
      ExpenseDraft(:final accountId) => accountId,
      _ => throw const DomainException(
        'Este movimiento no puede cambiar de tipo desde aquí. Usa "Editar '
        'todo".',
      ),
    };
    if (this case ExpenseDraft(installments: > 1)) {
      throw const DomainException(
        'Una compra a cuotas no puede convertirse en ingreso.',
      );
    }
    return switch (type) {
      TransactionType.income => IncomeDraft(
        date: date,
        amount: amount,
        accountId: accountId,
        categoryId: categoryId,
        description: description,
      ),
      TransactionType.expense => ExpenseDraft(
        date: date,
        amount: amount,
        accountId: accountId,
        categoryId: categoryId,
        description: description,
      ),
      _ => throw const DomainException(
        'Solo se puede cambiar entre gasto e ingreso desde aquí. Usa "Editar '
        'todo".',
      ),
    };
  }
}

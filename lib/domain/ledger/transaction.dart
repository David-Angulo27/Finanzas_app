import '../../core/local_date.dart';
import '../../core/money/exchange_rate.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import '../cards/installment_terms.dart';
import '../errors.dart';
import '../loans/loan_payment_kind.dart';
import 'gmf.dart';

/// Tipo de operación. Se guarda por nombre en la base de datos.
///
/// compra ≠ cuota de manejo ≠ pago de tarjeta ≠ devolución: cada uno es un
/// tipo distinto con reglas propias en `LedgerRules`.
enum TransactionType {
  income('Ingreso'),
  expense('Gasto'),
  transfer('Transferencia'),

  /// Pago de la deuda de una tarjeta desde una cuenta. NO es un gasto: el
  /// gasto se registró al comprar.
  cardPayment('Pago de tarjeta'),

  /// Cargo de la tarjeta que no es una compra: cuota de manejo, intereses,
  /// comisiones. Sí es un gasto y aumenta la deuda.
  cardFee('Cargo de tarjeta'),

  /// Devolución de un gasto: vinculada a la compra original, REDUCE el gasto
  /// (no es un ingreso). Hereda la categoría del gasto.
  refund('Devolución'),

  /// Ajuste de conciliación: la diferencia entre el saldo de la app y el
  /// real, con su motivo. No es ingreso ni gasto.
  adjustment('Ajuste'),

  /// Dinero prestado a una persona (o recibido en préstamo): mueve dinero
  /// entre una cuenta y una deuda. No es ingreso ni gasto.
  loan('Préstamo'),

  /// Pago (total o parcial) de una deuda con una persona, en cualquiera de
  /// los dos sentidos. No es ingreso ni gasto.
  debtPayment('Pago de deuda'),

  /// Gasto dividido entre varias personas. Solo MI parte es gasto; las
  /// partes de los demás son deudas (me deben, o le debo a quien pagó).
  sharedExpense('Gasto compartido'),

  /// Dinero que prestó un banco (D68): entra a una cuenta y sube la deuda
  /// del préstamo. No es un ingreso.
  bankLoan('Préstamo recibido'),

  /// Cuota de un préstamo del banco (D68): el capital baja la deuda y solo
  /// los intereses y el seguro son gasto.
  bankLoanPayment('Cuota de préstamo'),

  /// Avance de una tarjeta de crédito (D100): el dinero llega a una cuenta y
  /// la deuda de la tarjeta sube. No es un ingreso: lo prestó el banco. Su
  /// comisión, si la hay, es otro movimiento ligado a él.
  cashAdvance('Avance');

  const TransactionType(this.label);

  final String label;

  /// Tipos que se registran y editan en el panel general de movimientos.
  /// Los demás tienen su propio panel (devolución, ajuste, deudas).
  bool get usesGeneralEditor => switch (this) {
    income || expense || transfer || cardPayment || cardFee => true,
    refund ||
    adjustment ||
    loan ||
    debtPayment ||
    sharedExpense ||
    bankLoan ||
    bankLoanPayment ||
    cashAdvance => false,
  };

  /// Mueve dinero entre cuentas propias o deudas: no es ingreso ni gasto.
  bool get isMove => switch (this) {
    transfer ||
    cardPayment ||
    loan ||
    debtPayment ||
    bankLoan ||
    cashAdvance => true,
    _ => false,
  };

  /// Se muestra con el importe que se movió, sin signo: no es un gasto, o
  /// solo lo es una parte.
  bool get showsPlainAmount => isMove || this == bankLoanPayment;
}

/// Partida: el efecto de una operación sobre una cuenta.
final class Entry {
  const Entry({required this.accountId, required this.amount});

  final String accountId;

  /// Con signo: positivo aumenta el saldo de la cuenta, negativo lo reduce.
  final Money amount;
}

/// Operación en la que interviene otra moneda (D67): el importe en ella y la
/// tasa con la que se convirtió. Es una copia propia del movimiento: si
/// después se usa otra tasa, este no cambia.
final class CurrencyExchange {
  const CurrencyExchange({required this.original, required this.rate});

  /// Importe en la otra moneda. En un gasto o ingreso, lo que se pagó o
  /// cobró (20 dólares con una tarjeta en pesos). Entre dos cuentas, lo que
  /// entra o sale de la segunda (el destino, la tarjeta o la deuda).
  final Money original;
  final ExchangeRate rate;

  /// "US$20,00 · 1 USD = $4.100".
  String get label => '${MoneyFormatter.format(original)} · ${rate.label}';

  /// A partir de los dos importes; la tasa sale de ellos.
  static CurrencyExchange? fromTotals(Money amount, Money original) {
    final rate = ExchangeRate.between(amount, original);
    return rate == null
        ? null
        : CurrencyExchange(original: original, rate: rate);
  }

  @override
  bool operator ==(Object other) =>
      other is CurrencyExchange &&
      other.original == original &&
      other.rate == rate;

  @override
  int get hashCode => Object.hash(original, rate);
}

/// Lo que el usuario quiere registrar. `LedgerRules` lo valida y lo convierte
/// en partidas; nunca se escriben partidas "a mano" desde la interfaz.
sealed class TransactionDraft {
  const TransactionDraft({
    required this.date,
    required this.amount,
    this.description,
    this.debitCardId,
    this.exchange,
    this.gmf,
  });

  final LocalDate date;

  /// Importe positivo; el signo de cada partida lo decide el tipo. Siempre
  /// en la moneda de la cuenta principal (la que paga o recibe).
  final Money amount;

  /// Si interviene otra moneda (D67).
  final CurrencyExchange? exchange;

  /// El cuatro por mil (D106), aparte de [amount]: solo en gastos, ingresos
  /// y transferencias en pesos. `null` = no se aplicó.
  final Money? gmf;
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
    super.exchange,
    super.gmf,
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
    super.exchange,
    super.gmf,
    this.installments = 1,
    this.terms,
  });

  /// Cuenta que paga: efectivo/banco (reduce disponible) o tarjeta de crédito
  /// (aumenta la deuda, no toca el disponible).
  final String accountId;
  final String categoryId;

  /// Número de cuotas (solo con tarjeta). Con más de 1 se crea un plan de
  /// cuotas; la deuda aumenta por el total desde el día de la compra.
  final int installments;

  /// Intereses y nota de la compra a cuotas (D67); `null` = tasa cero, sin
  /// nota.
  final InstallmentTerms? terms;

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
    super.exchange,
    super.gmf,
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
    super.exchange,
  });

  final String fromAccountId;
  final String cardId;

  @override
  TransactionType get type => TransactionType.cardPayment;
}

/// Devolución de [originalId] (un gasto o cargo de tarjeta). El dinero
/// vuelve a [accountId]: normalmente la misma cuenta o tarjeta que pagó.
final class RefundDraft extends TransactionDraft {
  const RefundDraft({
    required super.date,
    required super.amount,
    required this.originalId,
    required this.accountId,
    super.description,
  });

  final String originalId;
  final String accountId;

  @override
  TransactionType get type => TransactionType.refund;
}

/// Ajuste de conciliación. [amount] es positivo; [increase] dice si sube o
/// baja el saldo de la cuenta. El motivo ([description]) es obligatorio.
final class AdjustmentDraft extends TransactionDraft {
  const AdjustmentDraft({
    required super.date,
    required super.amount,
    required this.accountId,
    required this.increase,
    required String reason,
  }) : super(description: reason);

  final String accountId;
  final bool increase;

  @override
  TransactionType get type => TransactionType.adjustment;
}

/// Préstamo con una persona. Si [debtId] es "me deben", el dinero sale de
/// [accountId] y la persona te debe más; si es "debo", el dinero entra a
/// [accountId] y tú le debes más.
final class LoanDraft extends TransactionDraft {
  const LoanDraft({
    required super.date,
    required super.amount,
    required this.accountId,
    required this.debtId,
    super.description,
    super.exchange,
  });

  final String accountId;
  final String debtId;

  @override
  TransactionType get type => TransactionType.loan;
}

/// Pago de una deuda con una persona. Si [debtId] es "me deben", la persona
/// te paga y el dinero entra a [accountId]; si es "debo", el dinero sale de
/// [accountId]. Nunca supera lo pendiente.
final class DebtPaymentDraft extends TransactionDraft {
  const DebtPaymentDraft({
    required super.date,
    required super.amount,
    required this.accountId,
    required this.debtId,
    super.description,
    super.exchange,
  });

  final String accountId;
  final String debtId;

  @override
  TransactionType get type => TransactionType.debtPayment;
}

/// Parte de un gasto compartido. [personId] nulo = mi parte.
final class SharedPart {
  const SharedPart({
    required this.share,
    this.personId,
    this.personName,
    this.debtId,
    this.isPayer = false,
  });

  final String? personId;

  /// Solo para mostrar.
  final String? personName;

  /// Lo que le corresponde (positivo o cero).
  final Money share;

  /// Deuda interna que representa esta parte (la crea el repositorio): "me
  /// debe" si pagué yo, "le debo" en mi parte si pagó otra persona.
  final String? debtId;

  /// ¿Esta persona pagó la cuenta?
  final bool isPayer;

  bool get isMine => personId == null;

  SharedPart copyWith({Money? share, String? debtId, bool? isPayer}) =>
      SharedPart(
        share: share ?? this.share,
        personId: personId,
        personName: personName,
        debtId: debtId ?? this.debtId,
        isPayer: isPayer ?? this.isPayer,
      );
}

/// Gasto compartido de [amount] (el total). Pagué yo desde
/// [paidByAccountId], o pagó la persona [payerPersonId] (y entonces le debo
/// mi parte). [parts] suma exactamente el total e incluye la mía.
final class SharedExpenseDraft extends TransactionDraft {
  const SharedExpenseDraft({
    required super.date,
    required super.amount,
    required this.categoryId,
    required this.parts,
    this.paidByAccountId,
    this.payerPersonId,
    this.payerDebtId,
    super.description,
    super.debitCardId,
    super.exchange,
  });

  final String categoryId;
  final List<SharedPart> parts;
  final String? paidByAccountId;
  final String? payerPersonId;

  /// Deuda "le debo" con quien pagó (la crea el repositorio).
  final String? payerDebtId;

  @override
  TransactionType get type => TransactionType.sharedExpense;

  bool get paidByMe => paidByAccountId != null;

  SharedPart? get myPart => parts.where((p) => p.isMine).firstOrNull;

  /// Mi gasto real.
  Money get myShare => myPart?.share ?? Money.zero(amount.currencyCode);

  SharedExpenseDraft copyWith({
    LocalDate? date,
    Money? amount,
    String? categoryId,
    String? description,
    List<SharedPart>? parts,
    String? paidByAccountId,
    String? payerDebtId,
  }) => SharedExpenseDraft(
    date: date ?? this.date,
    amount: amount ?? this.amount,
    categoryId: categoryId ?? this.categoryId,
    parts: parts ?? this.parts,
    paidByAccountId: paidByAccountId ?? this.paidByAccountId,
    payerPersonId: payerPersonId,
    payerDebtId: payerDebtId ?? this.payerDebtId,
    description: description ?? this.description,
    debitCardId: debitCardId,
    exchange: exchange,
  );
}

/// Dinero que prestó un banco: entra a [accountId] y se debe en [loanId].
final class BankLoanDraft extends TransactionDraft {
  const BankLoanDraft({
    required super.date,
    required super.amount,
    required this.accountId,
    required this.loanId,
    super.description,
  });

  final String accountId;

  /// La cuenta del préstamo.
  final String loanId;

  @override
  TransactionType get type => TransactionType.bankLoan;
}

/// Pago de un préstamo del banco. [amount] es todo lo que sale de la
/// cuenta; lo que no es [interest] ni [insurance] baja la deuda.
final class LoanPaymentDraft extends TransactionDraft {
  const LoanPaymentDraft({
    required super.date,
    required super.amount,
    required this.fromAccountId,
    required this.loanId,
    required this.interest,
    required this.insurance,
    required this.categoryId,
    this.kind = LoanPaymentKind.installment,
    this.newInstallment,
    super.description,
    super.debitCardId,
  });

  final String fromAccountId;
  final String loanId;
  final LoanPaymentKind kind;

  /// Cuota que queda desde un abono a capital; `null` = la misma.
  final Money? newInstallment;
  final Money interest;
  final Money insurance;

  /// Categoría de los intereses y el seguro.
  final String categoryId;

  Money get capital => amount - interest - insurance;

  @override
  TransactionType get type => TransactionType.bankLoanPayment;
}

/// Cómo se repartió el pago de un préstamo.
typedef LoanSplit = ({
  String loanId,
  LoanPaymentKind kind,
  Money interest,
  Money insurance,
  Money? newInstallment,
});

final class CardFeeDraft extends TransactionDraft {
  const CardFeeDraft({
    required super.date,
    required super.amount,
    required this.cardId,
    required this.categoryId,
    super.description,
    super.exchange,
  });

  final String cardId;
  final String categoryId;

  @override
  TransactionType get type => TransactionType.cardFee;
}

/// Avance de una tarjeta de crédito (D100): [amount], en la moneda de la
/// tarjeta, sube la deuda de [cardId] y llega a [toAccountId] (con
/// [exchange] si esa cuenta está en otra moneda). Siempre crea su plan de
/// cuotas, también a una sola cuota, para seguir lo que falta.
final class CashAdvanceDraft extends TransactionDraft {
  const CashAdvanceDraft({
    required super.date,
    required super.amount,
    required this.cardId,
    required this.toAccountId,
    super.description,
    super.exchange,
    this.installments = 1,
    this.terms,
  });

  final String cardId;
  final String toAccountId;
  final int installments;

  /// Intereses y nota; `null` = tasa cero.
  final InstallmentTerms? terms;

  @override
  TransactionType get type => TransactionType.cashAdvance;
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
    this.terms,
    this.original,
    this.exchangeMicros,
    this.gmf,
    this.attachmentCount = 0,
    this.debitCardId,
    this.debitCardLabel,
    this.recurringRuleId,
    this.refundOfId,
    this.feeOfId,
    this.isSavings = false,
    this.refunded,
    this.sharedParts,
    this.loanSplit,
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

  /// Intereses y nota de la compra a cuotas.
  final InstallmentTerms? terms;

  /// Si intervino otra moneda (D67): el importe en ella y la tasa.
  final Money? original;
  final int? exchangeMicros;

  CurrencyExchange? get exchange => switch ((original, exchangeMicros)) {
    (final original?, final micros?) => CurrencyExchange(
      original: original,
      rate: ExchangeRate.of(original.currencyCode, currencyCode, micros),
    ),
    _ => null,
  };

  /// El cuatro por mil (D106), si se aplicó. Ya está en las partidas: lo
  /// que movió la cuenta es [total]; [amount] es el valor original.
  final Money? gmf;

  /// Comprobantes adjuntos (punto 24).
  final int attachmentCount;

  /// Tarjeta débito con la que se pagó, si se indicó.
  final String? debitCardId;
  final String? debitCardLabel;

  /// Regla recurrente que generó el movimiento, si la hay.
  final String? recurringRuleId;

  /// En una devolución: el gasto original.
  final String? refundOfId;

  /// En la comisión de un avance (D100): el avance.
  final String? feeOfId;

  /// Un aporte a ahorros confirmado (D101): lo registró un recurrente de
  /// ahorro. Es una transferencia entre cuentas propias, no un gasto.
  final bool isSavings;

  /// En un gasto: lo devuelto hasta ahora (devoluciones no eliminadas).
  final Money? refunded;

  /// En un gasto compartido: las partes (incluida la mía).
  final List<SharedPart>? sharedParts;

  /// En la cuota de un préstamo: qué parte es gasto.
  final LoanSplit? loanSplit;

  /// En un gasto compartido: el total de la cuenta.
  Money? get sharedTotal => sharedParts?.fold<Money>(
    Money.zero(currencyCode),
    (sum, p) => sum + p.share,
  );

  /// Cómo se llama en las listas.
  String get title => switch (type) {
    TransactionType.refund || TransactionType.adjustment =>
      type.label + (description == null ? '' : ': $description'),
    // Su categoría es solo la de los intereses.
    TransactionType.bankLoanPayment =>
      description ??
          (loanSplit?.kind == LoanPaymentKind.extra
              ? LoanPaymentKind.extra.label
              : type.label),
    _ => description ?? categoryName ?? type.label,
  };

  /// Moneda de la cuenta principal.
  String get currencyCode => mainLine.amount.currencyCode;

  /// Cuenta "principal" del movimiento: la que paga en gastos y cargos, la
  /// que recibe en ingresos, la de origen en transferencias y pagos.
  TransactionLine get mainLine => switch (type) {
    TransactionType.income ||
    TransactionType.refund ||
    TransactionType.bankLoan => destination ?? lines.first,
    TransactionType.adjustment => lines.first,
    TransactionType.loan || TransactionType.debtPayment =>
      lines.where((l) => !l.isPersonDebt).firstOrNull ?? lines.first,
    _ => source ?? lines.first,
  };

  /// En préstamos y pagos de deuda: la línea de la deuda con la persona.
  TransactionLine? get debtLine =>
      lines.where((l) => l.isPersonDebt).firstOrNull;

  /// "Pagado con …" / "Recibido en …": de dónde salió o a dónde llegó el
  /// dinero. Con tarjeta débito se nombra la tarjeta.
  String get moneyTrail => switch (type) {
    TransactionType.income => 'Recibido en ${mainLine.accountName}',
    TransactionType.refund => 'Devuelto a ${mainLine.accountName}',
    TransactionType.adjustment => 'Ajuste en ${mainLine.accountName}',
    TransactionType.sharedExpense => switch (sharedParts
        ?.where((p) => p.isPayer)
        .firstOrNull) {
      SharedPart(:final personName?) => 'Pagó $personName',
      _ => 'Pagado con ${debitCardLabel ?? mainLine.accountName}',
    },
    TransactionType.transfer ||
    TransactionType.cardPayment ||
    TransactionType.loan ||
    TransactionType.debtPayment ||
    TransactionType.bankLoan ||
    TransactionType.bankLoanPayment ||
    TransactionType.cashAdvance =>
      '${debitCardLabel ?? source?.accountName ?? '?'} → '
          '${destination?.accountName ?? '?'}',
    _ => 'Pagado con ${debitCardLabel ?? mainLine.accountName}',
  };

  /// Efecto en ingresos/gastos: suma de partidas (0 en transferencias, que
  /// pueden ser entre monedas distintas).
  Money get effect => type.isMove
      ? Money.zero(currencyCode)
      : lines.map((l) => l.amount).reduce((a, b) => a + b);

  /// Importe positivo de la operación, en la moneda de la cuenta principal:
  /// el valor original, sin el cuatro por mil. Lo que se pagó en otra moneda
  /// está en [exchange].
  Money get amount {
    final moved = _moved;
    return switch (gmf) {
      null => moved,
      final g when type == TransactionType.income => moved + g,
      final g => moved - g,
    };
  }

  /// Lo que movió la cuenta principal, positivo: el valor original más el
  /// cuatro por mil (en un ingreso, menos: llegó el neto).
  Money get total => gmf == null ? amount : _moved;

  Money get _moved => switch (type) {
    // El total de la cuenta (mi gasto real es [effect]).
    TransactionType.sharedExpense => sharedTotal ?? effect.abs(),
    TransactionType.transfer ||
    TransactionType.cardPayment ||
    TransactionType.loan ||
    TransactionType.debtPayment ||
    TransactionType.bankLoan ||
    TransactionType.bankLoanPayment ||
    TransactionType.cashAdvance => mainLine.amount.abs(),
    _ => effect.abs(),
  };

  /// El importe en [code], si el movimiento es de esa moneda o se pagó en
  /// ella.
  Money? amountIn(String code) => currencyCode == code
      ? amount
      : original?.currencyCode == code
      ? original
      : null;

  TransactionLine? get source =>
      lines.where((l) => l.amount.isNegative).firstOrNull;
  TransactionLine? get destination =>
      lines.where((l) => l.amount.isPositive).firstOrNull;

  /// Reconstruye el borrador para poder editar la operación.
  TransactionDraft toDraft() => switch (type) {
    TransactionType.income => IncomeDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      gmf: gmf,
      accountId: destination!.accountId,
      categoryId: categoryId!,
      description: description,
    ),
    TransactionType.expense => ExpenseDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      gmf: gmf,
      terms: terms,
      accountId: source!.accountId,
      categoryId: categoryId!,
      description: description,
      debitCardId: debitCardId,
      installments: installmentCount ?? 1,
    ),
    TransactionType.transfer => TransferDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      gmf: gmf,
      fromAccountId: source!.accountId,
      toAccountId: destination!.accountId,
      description: description,
      debitCardId: debitCardId,
    ),
    TransactionType.cardPayment => CardPaymentDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      fromAccountId: source!.accountId,
      cardId: destination!.accountId,
      description: description,
      debitCardId: debitCardId,
    ),
    TransactionType.cardFee => CardFeeDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      cardId: source!.accountId,
      categoryId: categoryId!,
      description: description,
    ),
    TransactionType.refund => RefundDraft(
      date: date,
      amount: amount,
      originalId: refundOfId!,
      accountId: mainLine.accountId,
      description: description,
    ),
    TransactionType.adjustment => AdjustmentDraft(
      date: date,
      amount: amount,
      accountId: mainLine.accountId,
      increase: effect.isPositive,
      reason: description ?? '',
    ),
    TransactionType.loan => LoanDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      accountId: mainLine.accountId,
      debtId: debtLine!.accountId,
      description: description,
    ),
    TransactionType.debtPayment => DebtPaymentDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      accountId: mainLine.accountId,
      debtId: debtLine!.accountId,
      description: description,
    ),
    TransactionType.bankLoan => BankLoanDraft(
      date: date,
      amount: amount,
      accountId: destination!.accountId,
      loanId: source!.accountId,
      description: description,
    ),
    TransactionType.bankLoanPayment => LoanPaymentDraft(
      date: date,
      amount: amount,
      fromAccountId: source!.accountId,
      loanId: loanSplit!.loanId,
      interest: loanSplit!.interest,
      insurance: loanSplit!.insurance,
      kind: loanSplit!.kind,
      newInstallment: loanSplit!.newInstallment,
      categoryId: categoryId!,
      description: description,
      debitCardId: debitCardId,
    ),
    TransactionType.cashAdvance => CashAdvanceDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      cardId: source!.accountId,
      toAccountId: destination!.accountId,
      description: description,
      installments: installmentCount ?? 1,
      terms: terms,
    ),
    TransactionType.sharedExpense => () {
      final parts = sharedParts ?? const <SharedPart>[];
      final payer = parts.where((p) => p.isPayer && !p.isMine).firstOrNull;
      return SharedExpenseDraft(
        date: date,
        amount: amount,
        categoryId: categoryId!,
        parts: parts,
        paidByAccountId: payer == null ? source?.accountId : null,
        payerPersonId: payer?.personId,
        payerDebtId: payer == null ? null : source?.accountId,
        description: description,
        debitCardId: debitCardId,
        exchange: exchange,
      );
    }(),
  };
}

final class TransactionLine {
  const TransactionLine({
    required this.accountId,
    required this.accountName,
    required this.amount,
    this.isCreditCard = false,
    this.isPersonDebt = false,
  });

  final String accountId;
  final String accountName;
  final Money amount;

  /// ¿La cuenta es una tarjeta de crédito?
  final bool isCreditCard;

  /// ¿La cuenta es una deuda con una persona ("me deben" o "debo")?
  final bool isPersonDebt;
}

/// Cuánto sigue guardado un movimiento eliminado antes de borrarse para
/// siempre, por si hay que revisar un error (D76).
const deletedRetention = Duration(days: 30);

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
    final x = _exchangeFor(a);
    final g = Gmf.rescale(gmf, this.amount, a);
    return switch (this) {
      IncomeDraft(:final accountId, categoryId: final c) => IncomeDraft(
        date: d,
        amount: a,
        exchange: x,
        gmf: g,
        accountId: accountId,
        categoryId: categoryId ?? c,
        description: text,
      ),
      ExpenseDraft(
        :final accountId,
        categoryId: final c,
        :final installments,
        :final terms,
      ) =>
        ExpenseDraft(
          date: d,
          amount: a,
          exchange: x,
          gmf: g,
          terms: terms,
          accountId: accountId,
          categoryId: categoryId ?? c,
          description: text,
          debitCardId: debitCardId,
          installments: installments,
        ),
      TransferDraft(:final fromAccountId, :final toAccountId) => TransferDraft(
        date: d,
        amount: a,
        exchange: x,
        gmf: g,
        fromAccountId: fromAccountId,
        toAccountId: toAccountId,
        description: text,
        debitCardId: debitCardId,
      ),
      CardPaymentDraft(:final fromAccountId, :final cardId) => CardPaymentDraft(
        date: d,
        amount: a,
        exchange: x,
        fromAccountId: fromAccountId,
        cardId: cardId,
        description: text,
        debitCardId: debitCardId,
      ),
      CardFeeDraft(:final cardId, categoryId: final c) => CardFeeDraft(
        date: d,
        amount: a,
        exchange: x,
        cardId: cardId,
        categoryId: categoryId ?? c,
        description: text,
      ),
      RefundDraft(:final originalId, :final accountId) => RefundDraft(
        date: d,
        amount: a,
        originalId: originalId,
        accountId: accountId,
        description: text,
      ),
      AdjustmentDraft(:final accountId, :final increase) => AdjustmentDraft(
        date: d,
        amount: a,
        accountId: accountId,
        increase: increase,
        reason: text ?? '',
      ),
      LoanDraft(:final accountId, :final debtId) => LoanDraft(
        date: d,
        amount: a,
        exchange: x,
        accountId: accountId,
        debtId: debtId,
        description: text,
      ),
      DebtPaymentDraft(:final accountId, :final debtId) => DebtPaymentDraft(
        date: d,
        amount: a,
        exchange: x,
        accountId: accountId,
        debtId: debtId,
        description: text,
      ),
      CashAdvanceDraft(
        :final cardId,
        :final toAccountId,
        :final installments,
        :final terms,
      ) =>
        CashAdvanceDraft(
          date: d,
          amount: a,
          exchange: x,
          cardId: cardId,
          toAccountId: toAccountId,
          description: text,
          installments: installments,
          terms: terms,
        ),
      BankLoanDraft(:final accountId, :final loanId) => BankLoanDraft(
        date: d,
        amount: a == this.amount
            ? a
            : throw const DomainException(
                'El valor de un préstamo se cambia desde el préstamo.',
              ),
        accountId: accountId,
        loanId: loanId,
        description: text,
      ),
      final LoanPaymentDraft p => LoanPaymentDraft(
        date: d,
        // Hay que decir cuánto de la cuota son intereses.
        amount: a == p.amount
            ? a
            : throw const DomainException(
                'El valor de una cuota se cambia con "Editar todo", para '
                'repartirlo entre intereses y capital.',
              ),
        fromAccountId: p.fromAccountId,
        loanId: p.loanId,
        interest: p.interest,
        insurance: p.insurance,
        kind: p.kind,
        newInstallment: p.newInstallment,
        categoryId: categoryId ?? p.categoryId,
        description: text,
        debitCardId: debitCardId,
      ),
      final SharedExpenseDraft s => () {
        // El importe se reparte entre las partes: se cambia desde el gasto
        // compartido, no con una edición rápida.
        if (a != s.amount) {
          throw const DomainException(
            'El total de un gasto compartido se cambia desde el gasto (las '
            'partes deben sumar el total).',
          );
        }
        return s.copyWith(date: d, categoryId: categoryId, description: text);
      }(),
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
      exchange: exchange,
      gmf: gmf,
      accountId: accountId,
      categoryId: categoryId,
      description: description,
    ),
    ExpenseDraft(:final categoryId, :final installments, :final terms) =>
      ExpenseDraft(
        date: date,
        amount: amount,
        exchange: exchange,
        gmf: gmf,
        terms: terms,
        accountId: accountId,
        categoryId: categoryId,
        description: description,
        debitCardId: debitCardId,
        installments: installments,
      ),
    TransferDraft(:final toAccountId) => TransferDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      gmf: gmf,
      fromAccountId: accountId,
      toAccountId: toAccountId,
      description: description,
      debitCardId: debitCardId,
    ),
    CardPaymentDraft(:final cardId) => CardPaymentDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      fromAccountId: accountId,
      cardId: cardId,
      description: description,
      debitCardId: debitCardId,
    ),
    CardFeeDraft(:final categoryId) => CardFeeDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      cardId: accountId,
      categoryId: categoryId,
      description: description,
    ),
    RefundDraft(:final originalId) => RefundDraft(
      date: date,
      amount: amount,
      originalId: originalId,
      accountId: accountId,
      description: description,
    ),
    AdjustmentDraft(:final increase) => AdjustmentDraft(
      date: date,
      amount: amount,
      accountId: accountId,
      increase: increase,
      reason: description ?? '',
    ),
    LoanDraft(:final debtId) => LoanDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      accountId: accountId,
      debtId: debtId,
      description: description,
    ),
    DebtPaymentDraft(:final debtId) => DebtPaymentDraft(
      date: date,
      amount: amount,
      exchange: exchange,
      accountId: accountId,
      debtId: debtId,
      description: description,
    ),
    // La tarjeta de un avance no se cambia: se edita desde la tarjeta.
    CashAdvanceDraft(:final cardId) when cardId != accountId =>
      throw const DomainException(
        'La tarjeta de un avance se cambia desde el avance.',
      ),
    CashAdvanceDraft() => this,
    BankLoanDraft(:final loanId) => BankLoanDraft(
      date: date,
      amount: amount,
      accountId: accountId,
      loanId: loanId,
      description: description,
    ),
    final LoanPaymentDraft p => LoanPaymentDraft(
      date: date,
      amount: amount,
      fromAccountId: accountId,
      loanId: p.loanId,
      interest: p.interest,
      insurance: p.insurance,
      kind: p.kind,
      newInstallment: p.newInstallment,
      categoryId: p.categoryId,
      description: description,
      debitCardId: debitCardId,
    ),
    final SharedExpenseDraft s =>
      s.paidByMe
          ? SharedExpenseDraft(
              date: date,
              amount: amount,
              exchange: exchange,
              categoryId: s.categoryId,
              parts: s.parts,
              paidByAccountId: accountId,
              description: description,
              debitCardId: debitCardId,
            )
          : throw const DomainException(
              'Este gasto lo pagó otra persona. Cámbialo desde el gasto '
              'compartido.',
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
        exchange: exchange,
        gmf: gmf,
        accountId: accountId,
        categoryId: categoryId,
        description: description,
      ),
      TransactionType.expense => ExpenseDraft(
        date: date,
        amount: amount,
        exchange: exchange,
        gmf: gmf,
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

  /// Al cambiar solo el importe de un pago en otra moneda, lo que se pagó en
  /// ella sigue igual: lo que cambia es la tasa ("al final me cobraron…").
  CurrencyExchange? _exchangeFor(Money newAmount) {
    final x = exchange;
    if (x == null || newAmount == amount) return x;
    if (type.isMove) {
      throw const DomainException(
        'En este movimiento intervienen dos monedas. Usa "Editar todo" para '
        'cambiar el importe.',
      );
    }
    return CurrencyExchange.fromTotals(newAmount, x.original);
  }
}

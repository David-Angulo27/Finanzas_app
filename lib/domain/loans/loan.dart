import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import '../accounts/account.dart';
import '../cards/card_cycle.dart';
import '../cards/installment_terms.dart';
import '../errors.dart';
import '../institutions/account_look.dart';
import '../recurring/recurring.dart';

/// Qué es un pago de un préstamo.
enum LoanPaymentKind {
  /// Una cuota del plan: intereses, seguro y capital.
  installment('Cuota'),

  /// Dinero de más que va todo a la deuda.
  extra('Abono a capital');

  const LoanPaymentKind(this.label);

  final String label;
}

/// Condiciones de un préstamo de libre inversión: tasa y cuota fijas.
final class LoanTerms {
  const LoanTerms({
    required this.principal,
    required this.termCount,
    required this.installment,
    required this.insurance,
    required this.firstDue,
    this.rate,
    this.priorPaidCount = 0,
  });

  /// Lo que prestó el banco.
  final Money principal;

  /// `null` = sin intereses.
  final InterestRate? rate;

  /// Plazo: número total de cuotas.
  final int termCount;

  /// Cuota completa: capital, intereses y seguro.
  final Money installment;

  /// Parte de cada cuota que es seguro (cero si no tiene).
  final Money insurance;

  /// Vencimiento de la primera cuota sin pagar al crear el préstamo en la
  /// app: la número `priorPaidCount + 1`. Las demás vencen el mismo día de
  /// cada mes.
  final LocalDate firstDue;

  /// Cuotas pagadas antes de usar la app.
  final int priorPaidCount;

  String get currencyCode => principal.currencyCode;

  /// Vencimiento de la cuota [number] (la 1 es la primera del préstamo).
  LocalDate dueOf(int number) => CardCycle.clampDay(
    firstDue.year,
    firstDue.month + number - priorPaidCount - 1,
    firstDue.day,
  );

  /// Intereses de un mes sobre lo que se debe.
  Money interestOn(Money balance) =>
      rate?.monthlyInterest(balance) ?? Money.zero(currencyCode);
}

/// Una cuota por pagar, calculada.
final class LoanInstallment {
  const LoanInstallment({
    required this.number,
    required this.dueDate,
    required this.capital,
    required this.interest,
    required this.insurance,
    required this.balanceAfter,
  });

  final int number;
  final LocalDate dueDate;

  /// Lo que baja la deuda.
  final Money capital;
  final Money interest;
  final Money insurance;

  /// Lo que quedará debiendo después de pagarla.
  final Money balanceAfter;

  Money get total => capital + interest + insurance;

  /// Lo que sí es gasto.
  Money get cost => interest + insurance;
}

/// Un préstamo con lo que se debe hoy. Todo lo demás se calcula.
final class Loan {
  const Loan({
    required this.account,
    required this.terms,
    required this.pending,
    this.paidInApp = 0,
    required this.costPaid,
    this.paymentCount = 0,
    this.disbursementId,
    this.priority = RecurringPriority.essential,
  });

  final Account account;
  final LoanTerms terms;

  /// Capital que se debe: el saldo de la cuenta del préstamo, en positivo.
  final Money pending;

  /// Cuotas registradas en la app (sin las eliminadas).
  final int paidInApp;

  /// Pagos registrados, también los abonos.
  final int paymentCount;

  /// Intereses y seguros de las cuotas registradas.
  final Money costPaid;

  /// Movimiento con el que entró el dinero, si se registró.
  final String? disbursementId;
  final RecurringPriority priority;

  String get id => account.id;
  String get name => account.name;
  String get currencyCode => account.currencyCode;

  int get paidCount => terms.priorPaidCount + paidInApp;

  bool get isPaidOff => !pending.isPositive;

  /// Capital ya pagado.
  Money get paidCapital {
    final paid = terms.principal - pending;
    return paid.isNegative ? Money.zero(currencyCode) : paid;
  }

  /// Parte pagada del préstamo, entre 0 y 1 (solo para dibujarla).
  double get progress => terms.principal.isPositive
      ? (paidCapital.minor / terms.principal.minor).clamp(0.0, 1.0)
      : 0;

  /// Las cuotas que faltan.
  List<LoanInstallment> get schedule =>
      LoanRules.schedule(terms, balance: pending, paidCount: paidCount);

  /// La que sigue, o `null` si ya se pagó todo.
  LoanInstallment? get next => isPaidOff
      ? null
      : LoanRules.installmentAt(terms, balance: pending, number: paidCount + 1);

  bool isOverdue(LocalDate today) => next?.dueDate.isBefore(today) ?? false;
}

/// Reglas de los préstamos de libre inversión.
abstract final class LoanRules {
  /// 40 años.
  static const maxTerm = 480;

  /// Cuota fija que paga [principal] en [count] meses, con el seguro
  /// incluido: la misma fórmula del banco. En enteros; la última cuota
  /// recoge lo que sobre o falte por el redondeo.
  static Money installmentFor({
    required Money principal,
    required InterestRate? rate,
    required int count,
    Money? insurance,
  }) {
    final unit = principal.currency.visibleUnit;
    final p = BigInt.from(principal.minor);
    final BigInt numerator;
    final BigInt denominator;
    if (rate == null || rate.monthlyPpm == 0) {
      numerator = p;
      denominator = BigInt.from(count);
    } else {
      // cuota = P · i · f / (f − 1), con f = (1 + i)^n.
      final million = BigInt.from(1000000);
      final ppm = BigInt.from(rate.monthlyPpm);
      final scale = BigInt.from(10).pow(24);
      var factor = scale;
      for (var k = 0; k < count; k++) {
        factor = factor * (million + ppm) ~/ million;
      }
      numerator = p * ppm * factor;
      denominator = million * (factor - scale);
    }
    final step = denominator * BigInt.from(unit);
    final units = (numerator + step ~/ BigInt.two) ~/ step;
    final pure = Money(units.toInt() * unit, principal.currencyCode);
    return pure + (insurance ?? Money.zero(principal.currencyCode));
  }

  /// La cuota [number] si se debe [balance].
  static LoanInstallment installmentAt(
    LoanTerms terms, {
    required Money balance,
    required int number,
  }) {
    final interest = terms.interestOn(balance);
    var capital = terms.installment - terms.insurance - interest;
    if (capital.isNegative) capital = Money.zero(terms.currencyCode);
    // La última paga todo lo que falte.
    if (capital > balance || number >= terms.termCount) capital = balance;
    return LoanInstallment(
      number: number,
      dueDate: terms.dueOf(number),
      capital: capital,
      interest: interest,
      insurance: terms.insurance,
      balanceAfter: balance - capital,
    );
  }

  /// Intereses que suman [schedule].
  static Money interestOf(List<LoanInstallment> schedule, String currency) =>
      schedule.fold(Money.zero(currency), (s, i) => s + i.interest);

  /// Las cuotas que faltan si se debe [balance] y ya se pagaron
  /// [paidCount].
  static List<LoanInstallment> schedule(
    LoanTerms terms, {
    required Money balance,
    required int paidCount,
  }) {
    final result = <LoanInstallment>[];
    var left = balance;
    var number = paidCount + 1;
    while (left.isPositive) {
      final next = installmentAt(terms, balance: left, number: number++);
      result.add(next);
      left = next.balanceAfter;
    }
    return result;
  }

  /// Lo que se debe todavía después de pagar [paid] cuotas del plan. Es una
  /// propuesta: el saldo exacto lo dice el banco.
  static Money pendingAfter(LoanTerms terms, int paid) {
    var left = terms.principal;
    for (var n = 1; n <= paid && left.isPositive; n++) {
      left = installmentAt(terms, balance: left, number: n).balanceAfter;
    }
    return left;
  }

  static void validate(LoanInput input) {
    final terms = input.terms;
    final code = terms.currencyCode;
    if (!terms.principal.isPositive) {
      throw const DomainException('Escribe cuánto te prestaron.');
    }
    if (terms.rate case final r? when !r.isValid) {
      throw const DomainException(
        'La tasa de interés debe ser mayor que 0 % y hasta 100 %.',
      );
    }
    if (terms.termCount < 1 || terms.termCount > maxTerm) {
      throw const DomainException(
        'El plazo debe estar entre 1 y $maxTerm cuotas.',
      );
    }
    if (terms.priorPaidCount < 0 || terms.priorPaidCount >= terms.termCount) {
      throw const DomainException(
        'Las cuotas pagadas deben ser menos que el total de cuotas.',
      );
    }
    for (final m in [terms.installment, terms.insurance, input.pending]) {
      if (m.currencyCode != code) {
        throw const DomainException(
          'Todos los valores deben estar en la moneda del préstamo.',
        );
      }
    }
    if (terms.insurance.isNegative) {
      throw const DomainException('El seguro no puede ser negativo.');
    }
    if (!input.pending.isPositive) {
      throw const DomainException('Escribe cuánto te falta por pagar.');
    }
    if (input.pending > terms.principal) {
      throw DomainException(
        'Lo que falta por pagar no puede ser más de lo que te prestaron '
        '(${MoneyFormatter.format(terms.principal)}). Cuenta solo el '
        'capital, sin intereses.',
      );
    }
    final interest = terms.interestOn(input.pending);
    if (terms.installment <= terms.insurance + interest) {
      throw DomainException(
        'Con esa cuota nunca terminarías de pagar: solo los intereses y el '
        'seguro del mes son '
        '${MoneyFormatter.format(interest + terms.insurance)}. Revisa la '
        'cuota y la tasa.',
      );
    }
  }
}

/// Datos para crear o editar un préstamo.
final class LoanInput {
  const LoanInput({
    required this.name,
    required this.terms,
    required this.pending,
    required this.startDate,
    this.institution,
    this.look,
    this.depositAccountId,
  });

  final String name;
  final String? institution;
  final AccountLook? look;
  final LoanTerms terms;

  /// Capital que se debe en [startDate]: todo en un préstamo nuevo.
  final Money pending;

  /// Cuándo llegó el dinero (o cuándo se empezó a llevar en la app).
  final LocalDate startDate;

  /// Cuenta a la que llegó el dinero; `null` = no se registra la entrada.
  /// Solo se usa al crearlo.
  final String? depositAccountId;
}

/// Pago de una cuota. [amount] es todo lo que salió de la cuenta.
final class LoanPaymentInput {
  const LoanPaymentInput({
    required this.loanId,
    required this.date,
    required this.amount,
    required this.fromAccountId,
    required this.interest,
    required this.insurance,
    this.description,
  });

  final String loanId;
  final LocalDate date;
  final Money amount;
  final String fromAccountId;
  final Money interest;
  final Money insurance;
  final String? description;
}

abstract interface class LoanRepository {
  /// Préstamos con lo que se debe, los archivados al final.
  Stream<List<Loan>> watchLoans();

  Future<String> create(LoanInput input);

  Future<void> update(String loanId, LoanInput input);

  /// Solo si no tiene pagos. Con historial, se archiva.
  Future<void> delete(String loanId);

  Future<String> recordPayment(LoanPaymentInput input);
}

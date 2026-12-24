import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import '../accounts/account.dart';
import '../accounts/debit_card.dart';
import '../cards/installment_schedule.dart';
import '../categories/category.dart';
import '../errors.dart';
import '../loans/loan_payment_kind.dart';
import 'gmf.dart';
import 'transaction.dart';

/// Gasto al que apunta una devolución, con lo que ya se devolvió en OTRAS
/// devoluciones (sin contar la que se está editando).
final class RefundTarget {
  const RefundTarget({
    required this.id,
    required this.type,
    required this.amount,
    required this.date,
    required this.alreadyRefunded,
    this.categoryId,
    this.isDeleted = false,
  });

  final String id;
  final TransactionType type;

  /// Importe del gasto (positivo).
  final Money amount;
  final LocalDate date;
  final Money alreadyRefunded;
  final String? categoryId;
  final bool isDeleted;

  /// Lo que todavía se puede devolver.
  Money get refundable => amount - alreadyRefunded;
}

/// Reglas financieras: convierten un borrador en partidas válidas.
///
/// Es Dart puro (sin base de datos ni interfaz) para poder probar cada regla
/// de forma aislada. La capa de datos la llama dentro de una transacción de
/// base de datos antes de escribir.
abstract final class LedgerRules {
  /// Valida [draft] y devuelve sus partidas.
  ///
  /// [accounts], [categories] y [debitCards] deben contener las entidades
  /// referenciadas. [previous] es el borrador original cuando se está
  /// editando: permite conservar una cuenta, categoría o tarjeta ya
  /// archivada que la operación usaba, pero no elegir una archivada nueva.
  ///
  /// [refundTarget] es obligatorio para devoluciones. [debtPending] es lo
  /// pendiente de la deuda sin contar esta operación (pagos de deuda).
  static List<Entry> buildEntries(
    TransactionDraft draft, {
    required Map<String, Account> accounts,
    required Map<String, Category> categories,
    Map<String, DebitCard> debitCards = const {},
    TransactionDraft? previous,
    RefundTarget? refundTarget,
    Money? debtPending,
  }) {
    if (!draft.amount.isPositive) {
      throw const DomainException('El importe debe ser mayor que cero.');
    }
    _debitCard(draft, accounts, debitCards, previous);
    _exchange(draft);
    _gmf(draft);
    // El cuatro por mil (D106) se suma a lo que sale de la cuenta, o se resta
    // de lo que llega en un ingreso. Lo que recibe el destino de una
    // transferencia no cambia.
    final gmf = draft.gmf ?? Money.zero(draft.amount.currencyCode);

    switch (draft) {
      case IncomeDraft(:final accountId, :final categoryId):
        final account = _account(accounts, accountId, previous, 'destino');
        if (account.group != AccountGroup.available) {
          throw DomainException(
            'Un ingreso debe llegar a una cuenta de dinero disponible '
            '("${account.name}" es ${account.kind.label.toLowerCase()}).',
          );
        }
        _category(categories, categoryId, CategoryKind.income, previous);
        _sameCurrency(draft, account);
        return [Entry(accountId: account.id, amount: draft.amount - gmf)];

      case ExpenseDraft(
        :final accountId,
        :final categoryId,
        :final installments,
        :final terms,
      ):
        final account = _account(accounts, accountId, previous, 'de pago');
        final allowed =
            account.group == AccountGroup.available ||
            account.kind == AccountKind.creditCard;
        if (!allowed) {
          throw DomainException(
            'No se puede pagar un gasto con "${account.name}" '
            '(${account.kind.label.toLowerCase()}).',
          );
        }
        if (installments < 1 ||
            installments > InstallmentSchedule.maxInstallments) {
          throw const DomainException(
            'El número de cuotas debe estar entre 1 y '
            '${InstallmentSchedule.maxInstallments}.',
          );
        }
        if (installments > 1 && account.kind != AccountKind.creditCard) {
          throw const DomainException(
            'Solo las compras con tarjeta de crédito se pueden diferir a cuotas.',
          );
        }
        if (installments > 1) terms?.validate(installments);
        _category(categories, categoryId, CategoryKind.expense, previous);
        _sameCurrency(draft, account);
        // Con tarjeta: la partida negativa aumenta la deuda de la tarjeta y
        // el dinero disponible no cambia.
        return [Entry(accountId: account.id, amount: -(draft.amount + gmf))];

      case TransferDraft(:final fromAccountId, :final toAccountId):
        if (fromAccountId == toAccountId) {
          throw const DomainException(
            'La cuenta de origen y la de destino deben ser distintas.',
          );
        }
        final from = _account(accounts, fromAccountId, previous, 'de origen');
        final to = _account(accounts, toAccountId, previous, 'de destino');
        for (final a in [from, to]) {
          if (a.group != AccountGroup.available) {
            throw DomainException(
              'Las transferencias son entre cuentas propias de dinero '
              'disponible ("${a.name}" es ${a.kind.label.toLowerCase()}).',
            );
          }
        }
        _sameCurrency(draft, from);
        // Suma cero: ni ingreso ni gasto, el total disponible no cambia.
        // Entre monedas distintas, lo que sale y lo que llega son el mismo
        // dinero con la tasa del movimiento.
        return [
          Entry(accountId: from.id, amount: -(draft.amount + gmf)),
          Entry(accountId: to.id, amount: _amountIn(draft, from, to)),
        ];

      case CardPaymentDraft(:final fromAccountId, :final cardId):
        final from = _account(accounts, fromAccountId, previous, 'de pago');
        final card = _account(accounts, cardId, previous, 'tarjeta');
        if (from.group != AccountGroup.available) {
          throw DomainException(
            'La tarjeta se paga desde una cuenta de dinero disponible '
            '("${from.name}" es ${from.kind.label.toLowerCase()}).',
          );
        }
        _requireCard(card);
        _sameCurrency(draft, from);
        // Suma cero: reduce la cuenta y la deuda; NO crea un gasto nuevo (el
        // gasto ya se registró al comprar).
        return [
          Entry(accountId: from.id, amount: -draft.amount),
          Entry(accountId: card.id, amount: _amountIn(draft, from, card)),
        ];

      case CashAdvanceDraft(
        :final cardId,
        :final toAccountId,
        :final installments,
        :final terms,
      ):
        final card = _account(accounts, cardId, previous, 'tarjeta');
        final to = _account(accounts, toAccountId, previous, 'de destino');
        _requireCard(card);
        if (to.group != AccountGroup.available) {
          throw DomainException(
            'El dinero de un avance llega a una cuenta de dinero disponible '
            '("${to.name}" es ${to.kind.label.toLowerCase()}).',
          );
        }
        if (installments < 1 ||
            installments > InstallmentSchedule.maxInstallments) {
          throw const DomainException(
            'El número de cuotas debe estar entre 1 y '
            '${InstallmentSchedule.maxInstallments}.',
          );
        }
        terms?.validate(installments);
        _sameCurrency(draft, card);
        // Suma cero: la deuda de la tarjeta sube y la cuenta recibe lo mismo
        // (o su equivalente, con la tasa del movimiento). No es un ingreso.
        return [
          Entry(accountId: card.id, amount: -draft.amount),
          Entry(accountId: to.id, amount: _amountIn(draft, card, to)),
        ];

      case CardFeeDraft(:final cardId, :final categoryId):
        final card = _account(accounts, cardId, previous, 'tarjeta');
        _requireCard(card);
        _category(categories, categoryId, CategoryKind.expense, previous);
        _sameCurrency(draft, card);
        return [Entry(accountId: card.id, amount: -draft.amount)];

      case RefundDraft(:final accountId):
        final target = refundTarget;
        if (target == null || target.isDeleted) {
          throw const DomainException('El gasto que se devuelve no existe.');
        }
        if (!refundableTypes.contains(target.type)) {
          throw const DomainException(
            'Solo se pueden devolver gastos y cargos de tarjeta.',
          );
        }
        final account = _account(accounts, accountId, previous, 'de destino');
        if (account.group != AccountGroup.available &&
            account.kind != AccountKind.creditCard) {
          throw DomainException(
            'La devolución debe llegar a una cuenta de dinero disponible o a '
            'una tarjeta de crédito ("${account.name}" es '
            '${account.kind.label.toLowerCase()}).',
          );
        }
        if (account.currencyCode != target.amount.currencyCode) {
          throw DomainException(
            'La devolución debe llegar a una cuenta en '
            '${target.amount.currencyCode}, la moneda del gasto.',
          );
        }
        _sameCurrency(draft, account);
        if (draft.date.isBefore(target.date)) {
          throw const DomainException(
            'La devolución no puede ser anterior al gasto.',
          );
        }
        if (draft.amount > target.refundable) {
          throw DomainException(
            target.refundable.isPositive
                ? 'Solo quedan ${MoneyFormatter.format(target.refundable)} '
                      'por devolver de este gasto.'
                : 'Este gasto ya se devolvió por completo.',
          );
        }
        // Positiva: reduce el gasto (en la tarjeta, reduce la deuda).
        return [Entry(accountId: account.id, amount: draft.amount)];

      case AdjustmentDraft(:final accountId, :final increase):
        final account = _account(accounts, accountId, previous, 'a ajustar');
        if (account.group != AccountGroup.available &&
            !account.kind.isBankDebt) {
          throw DomainException(
            'Solo se ajustan cuentas de dinero disponible, tarjetas de '
            'crédito y préstamos ("${account.name}" es '
            '${account.kind.label.toLowerCase()}).',
          );
        }
        if ((draft.description ?? '').trim().isEmpty) {
          throw const DomainException(
            'Escribe el motivo del ajuste: queda en el historial.',
          );
        }
        _sameCurrency(draft, account);
        return [
          Entry(
            accountId: account.id,
            amount: increase ? draft.amount : -draft.amount,
          ),
        ];

      case LoanDraft(:final accountId, :final debtId):
        final (account, debt) = _debtPair(
          draft,
          accounts,
          accountId,
          debtId,
          previous,
        );
        // Suma cero: prestar no es gastar, y recibir un préstamo no es un
        // ingreso.
        final owedToMe = debt.kind == AccountKind.personReceivable;
        final lent = _amountIn(draft, account, debt);
        return [
          Entry(
            accountId: account.id,
            amount: owedToMe ? -draft.amount : draft.amount,
          ),
          Entry(accountId: debt.id, amount: owedToMe ? lent : -lent),
        ];

      case BankLoanDraft(:final accountId, :final loanId):
        final (account, loan) = _loanPair(
          draft,
          accounts,
          accountId,
          loanId,
          previous,
        );
        // Suma cero: lo que prestan no es un ingreso, hay que devolverlo.
        return [
          Entry(accountId: account.id, amount: draft.amount),
          Entry(accountId: loan.id, amount: -draft.amount),
        ];

      case final LoanPaymentDraft p:
        final (account, loan) = _loanPair(
          p,
          accounts,
          p.fromAccountId,
          p.loanId,
          previous,
        );
        _category(categories, p.categoryId, CategoryKind.expense, previous);
        for (final m in [p.interest, p.insurance]) {
          if (m.currencyCode != p.amount.currencyCode) {
            throw const DomainException(
              'Los intereses y el seguro deben estar en la moneda del '
              'préstamo.',
            );
          }
          if (m.isNegative) {
            throw const DomainException(
              'Los intereses y el seguro no pueden ser negativos.',
            );
          }
        }
        if (p.kind == LoanPaymentKind.extra && p.capital != p.amount) {
          throw const DomainException(
            'Un abono a capital baja la deuda completo: no lleva intereses '
            'ni seguro.',
          );
        }
        if (p.newInstallment case final m?
            when !m.isPositive || m.currencyCode != p.amount.currencyCode) {
          throw const DomainException('La cuota nueva no es válida.');
        }
        if (p.capital.isNegative) {
          throw DomainException(
            'Los intereses y el seguro suman '
            '${MoneyFormatter.format(p.interest + p.insurance)}: es más de '
            'lo que pagaste.',
          );
        }
        // De la cuenta sale todo; la deuda baja solo por el capital. La
        // diferencia son los intereses y el seguro: eso es el gasto.
        return [
          Entry(accountId: account.id, amount: -p.amount),
          if (p.capital.isPositive)
            Entry(accountId: loan.id, amount: p.capital),
        ];

      case final SharedExpenseDraft s:
        return _sharedEntries(s, accounts, categories, previous);

      case DebtPaymentDraft(:final accountId, :final debtId):
        final (account, debt) = _debtPair(
          draft,
          accounts,
          accountId,
          debtId,
          previous,
        );
        final paid = _amountIn(draft, account, debt);
        if (debtPending != null && paid > debtPending) {
          throw DomainException(
            debtPending.isPositive
                ? 'El pago supera lo pendiente de la deuda '
                      '(${MoneyFormatter.format(debtPending)}).'
                : 'Esta deuda ya está saldada.',
          );
        }
        final owedToMe = debt.kind == AccountKind.personReceivable;
        return [
          Entry(
            accountId: account.id,
            amount: owedToMe ? draft.amount : -draft.amount,
          ),
          Entry(accountId: debt.id, amount: owedToMe ? -paid : paid),
        ];
    }
  }

  /// Gasto compartido: si pagué yo, mi cuenta paga el total y la parte de
  /// cada persona queda como "me debe"; si pagó otra persona, solo mi parte
  /// queda como "le debo". En ambos casos el efecto es −(mi parte).
  static List<Entry> _sharedEntries(
    SharedExpenseDraft draft,
    Map<String, Account> accounts,
    Map<String, Category> categories,
    TransactionDraft? previous,
  ) {
    _category(categories, draft.categoryId, CategoryKind.expense, previous);
    final code = draft.amount.currencyCode;
    final mine = draft.parts.where((p) => p.isMine).toList();
    final others = draft.parts.where((p) => !p.isMine).toList();
    if (mine.length > 1) {
      throw const DomainException('Tu parte aparece dos veces.');
    }
    if (others.isEmpty) {
      throw const DomainException(
        'Agrega al menos otra persona para dividir el gasto.',
      );
    }
    final ids = others.map((p) => p.personId).toSet();
    if (ids.length != others.length) {
      throw const DomainException('Cada persona puede aparecer una sola vez.');
    }
    var sum = Money.zero(code);
    for (final p in draft.parts) {
      if (p.share.currencyCode != code) {
        throw const DomainException(
          'Todas las partes deben estar en la moneda del gasto.',
        );
      }
      if (p.share.isNegative || (!p.isMine && !p.share.isPositive)) {
        throw DomainException(
          'La parte de ${p.personName ?? 'cada persona'} debe ser mayor que '
          'cero.',
        );
      }
      sum += p.share;
    }
    if (sum != draft.amount) {
      throw DomainException(
        'Las partes suman ${MoneyFormatter.format(sum)} y el total es '
        '${MoneyFormatter.format(draft.amount)}.',
      );
    }

    Account debt(String? id, AccountKind kind) {
      final a = id == null ? null : accounts[id];
      if (a == null || a.kind != kind || a.currencyCode != code) {
        throw const DomainException('Falta la deuda de una de las partes.');
      }
      return a;
    }

    if (draft.paidByAccountId case final payerId?) {
      if (draft.payerPersonId != null) {
        throw const DomainException('Indica una sola persona que pagó.');
      }
      final payer = _account(accounts, payerId, previous, 'de pago');
      if (payer.group != AccountGroup.available &&
          payer.kind != AccountKind.creditCard) {
        throw DomainException(
          'No se puede pagar un gasto con "${payer.name}" '
          '(${payer.kind.label.toLowerCase()}).',
        );
      }
      _sameCurrency(draft, payer);
      return [
        Entry(accountId: payer.id, amount: -draft.amount),
        for (final p in others)
          Entry(
            accountId: debt(p.debtId, AccountKind.personReceivable).id,
            amount: p.share,
          ),
      ];
    }

    final payerPerson = draft.payerPersonId;
    if (payerPerson == null || !ids.contains(payerPerson)) {
      throw const DomainException(
        'Indica quién pagó: tú o una de las personas del gasto.',
      );
    }
    if (draft.debitCardId != null) {
      throw const DomainException(
        'Si pagó otra persona, no se usa tu tarjeta débito.',
      );
    }
    if (!draft.myShare.isPositive) {
      throw const DomainException(
        'Si no pagaste ni participas en el gasto, no hay nada que registrar.',
      );
    }
    return [
      Entry(
        accountId: debt(draft.payerDebtId, AccountKind.personPayable).id,
        amount: -draft.myShare,
      ),
    ];
  }

  /// Tipos de operación que admiten devoluciones.
  static const refundableTypes = {
    TransactionType.expense,
    TransactionType.cardFee,
  };

  /// Al editar un gasto que ya tiene devoluciones ([refunded] > 0): no puede
  /// dejar de ser un gasto, bajar de lo devuelto ni quedar después de su
  /// primera devolución.
  static void checkRefundedOriginal(
    TransactionDraft draft, {
    required Money refunded,
    required LocalDate firstRefundDate,
  }) {
    if (!refunded.isPositive) return;
    if (!refundableTypes.contains(draft.type)) {
      throw const DomainException(
        'Este gasto tiene devoluciones: no puede cambiar de tipo. Elimina '
        'primero las devoluciones.',
      );
    }
    if (draft.amount < refunded) {
      throw DomainException(
        'Ya se devolvieron ${MoneyFormatter.format(refunded)} de este gasto: '
        'el importe no puede ser menor.',
      );
    }
    if (draft.date.isAfter(firstRefundDate)) {
      throw const DomainException(
        'El gasto no puede quedar con una fecha posterior a su devolución.',
      );
    }
  }

  /// Una deuda con una persona nunca cambia de sentido: lo que te deben no
  /// baja de cero (eso sería que tú le debes) y viceversa. Protege contra
  /// pagar de más o eliminar el préstamo de una deuda con pagos.
  static void checkDebtBalance({
    required String name,
    required AccountKind kind,
    required Money balance,
  }) {
    if (kind == AccountKind.bankLoan && balance.isPositive) {
      throw DomainException(
        'Con este cambio habrías pagado ${MoneyFormatter.format(balance)} '
        'más de capital de lo que debes en "$name". Revisa el valor o los '
        'pagos de ese préstamo.',
      );
    }
    final flipped = switch (kind) {
      AccountKind.personReceivable => balance.isNegative,
      AccountKind.personPayable => balance.isPositive,
      _ => false,
    };
    if (flipped) {
      throw DomainException(
        'Este cambio dejaría la deuda "$name" con pagos por encima de lo '
        'prestado (${MoneyFormatter.format(balance.abs())} de más). Revisa '
        'primero los pagos de esa deuda.',
      );
    }
  }

  /// Si un cambio deja una cuenta de dinero disponible en negativo. Las que ya
  /// estaban en negativo admiten cambios que las acerquen a cero.
  static bool runsShort({required Money before, required Money after}) =>
      after.isNegative && after < before;

  /// No se puede gastar dinero que no hay: ninguna cuenta de dinero disponible
  /// queda en negativo por un cambio (D70). [name] es la cuenta o la tarjeta
  /// con la que se paga, como se lee en la frase.
  static void checkFunds({
    required String name,
    required Money before,
    required Money after,
  }) {
    if (!runsShort(before: before, after: after)) return;
    throw DomainException(
      'Saldo insuficiente en $name: hay ${MoneyFormatter.format(before)} y '
      'con este cambio quedaría en ${MoneyFormatter.format(after)}. Si en '
      'realidad hay más dinero, concilia la cuenta con su saldo real.',
    );
  }

  /// Cuenta de dinero disponible y deuda con una persona.
  static (Account, Account) _debtPair(
    TransactionDraft draft,
    Map<String, Account> accounts,
    String accountId,
    String debtId,
    TransactionDraft? previous,
  ) {
    final debt = accounts[debtId];
    if (debt == null || !debt.kind.isPersonDebt) {
      throw const DomainException('Selecciona una deuda válida.');
    }
    final account = _account(accounts, accountId, previous, '');
    if (account.group != AccountGroup.available) {
      throw DomainException(
        'El dinero de una deuda sale o entra a una cuenta de dinero '
        'disponible ("${account.name}" es '
        '${account.kind.label.toLowerCase()}).',
      );
    }
    _sameCurrency(draft, account);
    return (account, debt);
  }

  /// Cuenta de dinero disponible y préstamo del banco, en la misma moneda.
  static (Account, Account) _loanPair(
    TransactionDraft draft,
    Map<String, Account> accounts,
    String accountId,
    String loanId,
    TransactionDraft? previous,
  ) {
    final loan = accounts[loanId];
    if (loan == null || loan.kind != AccountKind.bankLoan) {
      throw const DomainException('Selecciona un préstamo válido.');
    }
    final account = _account(accounts, accountId, previous, '');
    if (account.group != AccountGroup.available) {
      throw DomainException(
        'El dinero de un préstamo entra o sale de una cuenta de dinero '
        'disponible ("${account.name}" es '
        '${account.kind.label.toLowerCase()}).',
      );
    }
    _sameCurrency(draft, account);
    if (loan.currencyCode != account.currencyCode) {
      throw DomainException(
        'El préstamo está en ${loan.currencyCode}: elige una cuenta en esa '
        'moneda.',
      );
    }
    return (account, loan);
  }

  /// La tarjeta débito es solo el medio de pago: debe ser de la cuenta de
  /// la que sale el dinero.
  static void _debitCard(
    TransactionDraft draft,
    Map<String, Account> accounts,
    Map<String, DebitCard> debitCards,
    TransactionDraft? previous,
  ) {
    final id = draft.debitCardId;
    if (id == null) return;
    final sourceId = switch (draft) {
      ExpenseDraft(:final accountId) => accountId,
      TransferDraft(:final fromAccountId) => fromAccountId,
      CardPaymentDraft(:final fromAccountId) => fromAccountId,
      LoanDraft(:final accountId) => accountId,
      DebtPaymentDraft(:final accountId) => accountId,
      LoanPaymentDraft(:final fromAccountId) => fromAccountId,
      SharedExpenseDraft(:final paidByAccountId?) => paidByAccountId,
      SharedExpenseDraft() ||
      IncomeDraft() ||
      BankLoanDraft() ||
      CashAdvanceDraft() ||
      CardFeeDraft() ||
      RefundDraft() ||
      AdjustmentDraft() => throw DomainException(
        'Un movimiento de tipo "${draft.type.label.toLowerCase()}" no se '
        'paga con tarjeta débito.',
      ),
    };
    final card = debitCards[id];
    if (card == null) {
      throw const DomainException('Selecciona una tarjeta débito válida.');
    }
    if (card.accountId != sourceId) {
      final account = accounts[sourceId];
      throw DomainException(
        'La tarjeta "${card.label}" no es de '
        '"${account?.name ?? 'esa cuenta'}". Elige una tarjeta de la cuenta '
        'que paga.',
      );
    }
    if (card.isArchived && previous?.debitCardId != id) {
      throw DomainException(
        'La tarjeta "${card.label}" está archivada. Reactívala para usarla.',
      );
    }
  }

  static void _requireCard(Account account) {
    if (account.kind != AccountKind.creditCard) {
      throw DomainException('"${account.name}" no es una tarjeta de crédito.');
    }
  }

  static Account _account(
    Map<String, Account> accounts,
    String id,
    TransactionDraft? previous,
    String role,
  ) {
    final account = accounts[id];
    if (account == null) {
      throw DomainException(
        role.isEmpty
            ? 'Selecciona una cuenta válida.'
            : 'Selecciona una cuenta $role válida.',
      );
    }
    if (account.isArchived && !_previousUsesAccount(previous, id)) {
      throw DomainException(
        'La cuenta "${account.name}" está archivada. Reactívala para usarla.',
      );
    }
    return account;
  }

  static void _category(
    Map<String, Category> categories,
    String id,
    CategoryKind expected,
    TransactionDraft? previous,
  ) {
    final category = categories[id];
    if (category == null) {
      throw const DomainException('Selecciona una categoría.');
    }
    if (category.kind != expected) {
      throw DomainException(
        '"${category.name}" es una categoría de '
        '${category.kind.label.toLowerCase()}, no de '
        '${expected.label.toLowerCase()}.',
      );
    }
    if (category.isArchived && !_previousUsesCategory(previous, id)) {
      throw DomainException(
        'La categoría "${category.name}" está desactivada.',
      );
    }
  }

  /// Comprueba la conversión de moneda: importe original, moneda y tasa
  /// tienen que cuadrar con el importe de la cuenta.
  static void _exchange(TransactionDraft draft) {
    final exchange = draft.exchange;
    if (exchange == null) return;
    final original = exchange.original;
    if (original.currencyCode == draft.amount.currencyCode) {
      throw const DomainException(
        'Las dos monedas son iguales: no hace falta tasa de cambio.',
      );
    }
    if (!original.isPositive) {
      throw const DomainException('El importe debe ser mayor que cero.');
    }
    if (!exchange.rate.isFor(
          original.currencyCode,
          draft.amount.currencyCode,
        ) ||
        !exchange.rate.matches(original, draft.amount)) {
      throw DomainException(
        'La tasa no cuadra: ${MoneyFormatter.format(original)} no son '
        '${MoneyFormatter.format(draft.amount)} con ${exchange.rate.label}.',
      );
    }
  }

  /// El cuatro por mil (D106): solo en gastos, ingresos y transferencias en
  /// pesos, sin otra moneda, mayor que cero y menor que el importe.
  static void _gmf(TransactionDraft draft) {
    final gmf = draft.gmf;
    if (gmf == null) return;
    final allowed = switch (draft) {
      IncomeDraft() || ExpenseDraft() || TransferDraft() => true,
      _ => false,
    };
    if (!allowed) {
      throw const DomainException(
        'El ${Gmf.label} solo se aplica a gastos, ingresos y transferencias.',
      );
    }
    if (!Gmf.appliesTo(draft.amount.currencyCode) ||
        gmf.currencyCode != draft.amount.currencyCode ||
        draft.exchange != null) {
      throw const DomainException(
        'El ${Gmf.label} solo se aplica a movimientos en pesos colombianos '
        '(COP), sin otra moneda.',
      );
    }
    if (!gmf.isPositive) {
      throw const DomainException(
        'El ${Gmf.label} debe ser mayor que cero. Si no lo cobraron, '
        'desactívalo.',
      );
    }
    if (gmf >= draft.amount) {
      throw const DomainException(
        'El ${Gmf.label} no puede ser igual o mayor que el valor del '
        'movimiento.',
      );
    }
  }

  /// Lo que entra o sale de la segunda cuenta ([other]): lo mismo, o su
  /// equivalente si está en otra moneda.
  static Money _amountIn(TransactionDraft draft, Account main, Account other) {
    if (main.currencyCode == other.currencyCode) return draft.amount;
    final original = draft.exchange?.original;
    if (original == null || original.currencyCode != other.currencyCode) {
      throw DomainException(
        '"${main.name}" está en ${main.currencyCode} y "${other.name}" en '
        '${other.currencyCode}: escribe la tasa de cambio.',
      );
    }
    return original;
  }

  static void _sameCurrency(TransactionDraft draft, Account account) {
    if (draft.amount.currencyCode != account.currencyCode) {
      throw DomainException(
        'El importe está en ${draft.amount.currencyCode} pero '
        '"${account.name}" maneja ${account.currencyCode}.',
      );
    }
  }

  static bool _previousUsesAccount(TransactionDraft? p, String id) =>
      p != null && accountsOf(p).contains(id);

  static bool _previousUsesCategory(TransactionDraft? p, String id) =>
      p != null && categoryOf(p) == id;

  /// Cuentas que toca el borrador.
  static List<String> accountsOf(TransactionDraft draft) => switch (draft) {
    IncomeDraft(:final accountId) => [accountId],
    ExpenseDraft(:final accountId) => [accountId],
    TransferDraft(:final fromAccountId, :final toAccountId) => [
      fromAccountId,
      toAccountId,
    ],
    CardPaymentDraft(:final fromAccountId, :final cardId) => [
      fromAccountId,
      cardId,
    ],
    CardFeeDraft(:final cardId) => [cardId],
    CashAdvanceDraft(:final cardId, :final toAccountId) => [
      cardId,
      toAccountId,
    ],
    RefundDraft(:final accountId) => [accountId],
    AdjustmentDraft(:final accountId) => [accountId],
    LoanDraft(:final accountId, :final debtId) => [accountId, debtId],
    DebtPaymentDraft(:final accountId, :final debtId) => [accountId, debtId],
    BankLoanDraft(:final accountId, :final loanId) => [accountId, loanId],
    LoanPaymentDraft(:final fromAccountId, :final loanId) => [
      fromAccountId,
      loanId,
    ],
    SharedExpenseDraft(
      :final paidByAccountId,
      :final payerDebtId,
      :final parts,
    ) =>
      [?paidByAccountId, ?payerDebtId, for (final p in parts) ?p.debtId],
  };

  /// Categoría que corresponde al borrador (o `null` si el tipo no la usa).
  static String? categoryOf(TransactionDraft draft) => switch (draft) {
    IncomeDraft(:final categoryId) => categoryId,
    ExpenseDraft(:final categoryId) => categoryId,
    CardFeeDraft(:final categoryId) => categoryId,
    SharedExpenseDraft(:final categoryId) => categoryId,
    LoanPaymentDraft(:final categoryId) => categoryId,
    // La devolución hereda la categoría del gasto (la fija el repositorio).
    TransferDraft() ||
    CardPaymentDraft() ||
    RefundDraft() ||
    AdjustmentDraft() ||
    LoanDraft() ||
    BankLoanDraft() ||
    CashAdvanceDraft() ||
    DebtPaymentDraft() => null,
  };
}

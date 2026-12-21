import '../../core/date_labels.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import '../cards/card.dart';
import '../debts/debt.dart';
import '../ledger/transaction.dart';
import '../loans/loan.dart';

/// Qué se puede ocultar en la vista previa antes de compartir (D88).
final class ShareOptions {
  const ShareOptions({this.showNote = true, this.showNames = true});

  /// El concepto que escribió la persona (su nota).
  final bool showNote;

  /// Los nombres de las otras personas.
  final bool showNames;

  ShareOptions copyWith({bool? showNote, bool? showNames}) => ShareOptions(
    showNote: showNote ?? this.showNote,
    showNames: showNames ?? this.showNames,
  );
}

/// Una línea del resumen: "Monto" → "$95.500".
typedef ShareRow = ({String label, String value});

/// Lo que se comparte, ya armado: el texto y la imagen salen de aquí, así que
/// los dos dicen exactamente lo mismo. La última de [rows] es el valor
/// principal (monto, total o saldo pendiente).
typedef ShareContent = ({
  String heading,
  List<ShareRow> rows,
  String? listTitle,
  List<ShareRow> list,
});

/// Un resumen que se puede compartir (D88). Solo tiene los campos permitidos:
/// se arma copiando esos campos, nunca guardando el movimiento o la deuda
/// completos. Por eso no puede llevar saldos de cuentas, bancos, tarjetas ni
/// el texto de un SMS.
sealed class ShareSummary {
  const ShareSummary();

  /// Si tiene un concepto escrito por la persona, que se puede ocultar.
  bool get hasNote;

  /// Si tiene nombres de otras personas, que se pueden ocultar.
  bool get hasNames;

  ShareContent content(ShareOptions options);
}

/// Una deuda con una persona: persona, concepto, monto original, abonos y
/// saldo pendiente.
final class DebtShare extends ShareSummary {
  const DebtShare({
    required this.personName,
    required this.concept,
    required this.direction,
    required this.original,
    required this.paid,
    required this.payments,
    required this.pending,
  });

  final String personName;
  final String concept;
  final DebtDirection direction;
  final Money original;
  final Money paid;

  /// Del más antiguo al más reciente.
  final List<({LocalDate date, Money amount})> payments;
  final Money pending;

  @override
  bool get hasNote => concept.trim().isNotEmpty;

  @override
  bool get hasNames => true;

  @override
  ShareContent content(ShareOptions options) => (
    heading: 'Deuda',
    rows: [
      if (options.showNames) (label: 'Persona', value: personName),
      (label: 'Quién debe', value: _who(options)),
      if (options.showNote && hasNote) (label: 'Concepto', value: concept),
      (label: 'Monto original', value: _money(original)),
      (label: 'Abonado', value: _money(paid)),
      (
        label: 'Saldo pendiente',
        value: pending.isPositive ? _money(pending) : 'Saldada',
      ),
    ],
    listTitle: payments.isEmpty ? null : 'Abonos',
    list: [
      for (final p in payments)
        (label: DateLabels.full(p.date), value: _money(p.amount)),
    ],
  );

  String _who(ShareOptions options) {
    final person = options.showNames ? personName : 'La otra persona';
    return switch (direction) {
      DebtDirection.owedToMe => '$person me debe',
      DebtDirection.iOwe =>
        'Le debo a ${options.showNames ? personName : 'la otra persona'}',
    };
  }
}

/// Un gasto compartido: total, número de personas y cuánto le toca a cada
/// una.
final class SharedExpenseShare extends ShareSummary {
  const SharedExpenseShare({
    required this.concept,
    required this.date,
    required this.total,
    required this.parts,
  });

  final String? concept;
  final LocalDate date;
  final Money total;

  /// Mi parte primero; [name] nulo = mi parte.
  final List<({String? name, Money share})> parts;

  @override
  bool get hasNote => concept?.trim().isNotEmpty ?? false;

  @override
  bool get hasNames => parts.any((p) => p.name != null);

  @override
  ShareContent content(ShareOptions options) {
    var other = 0;
    return (
      heading: 'Gasto compartido',
      rows: [
        if (options.showNote && hasNote) (label: 'Concepto', value: concept!),
        (label: 'Fecha', value: DateLabels.full(date)),
        (label: 'Personas', value: '${parts.length}'),
        (label: 'Total', value: _money(total)),
      ],
      listTitle: 'A cada uno le toca',
      list: [
        for (final p in parts)
          (
            label: switch (p.name) {
              null => 'Yo',
              final name when options.showNames => name,
              _ => 'Persona ${++other}',
            },
            value: _money(p.share),
          ),
      ],
    );
  }
}

/// Un movimiento: tipo, concepto, categoría, fecha y monto.
final class MovementShare extends ShareSummary {
  const MovementShare({
    required this.type,
    required this.concept,
    required this.category,
    required this.date,
    required this.amount,
  });

  final String type;
  final String? concept;

  /// Con su emoji, si tiene.
  final String? category;
  final LocalDate date;
  final Money amount;

  @override
  bool get hasNote => concept?.trim().isNotEmpty ?? false;

  @override
  bool get hasNames => false;

  @override
  ShareContent content(ShareOptions options) => (
    heading: 'Movimiento',
    rows: [
      (label: 'Tipo', value: type),
      if (options.showNote && hasNote) (label: 'Concepto', value: concept!),
      if (category != null) (label: 'Categoría', value: category!),
      (label: 'Fecha', value: DateLabels.full(date)),
      (label: 'Monto', value: _money(amount)),
    ],
    listTitle: null,
    list: const [],
  );
}

/// Una compra a cuotas con tarjeta: cuántas van y cuántas faltan. Nunca la
/// tarjeta ni la tasa; con intereses, el estimado de los que faltan.
final class InstallmentShare extends ShareSummary {
  const InstallmentShare({
    required this.concept,
    required this.category,
    required this.purchaseDate,
    required this.total,
    required this.count,
    required this.paidCount,
    required this.next,
    required this.pending,
    this.interestLeft,
  });

  final String? concept;
  final String? category;

  /// `null` en una compra anterior a la app: su fecha y su valor no se
  /// conocen.
  final LocalDate? purchaseDate;
  final Money? total;
  final int count;
  final int paidCount;

  /// La próxima cuota por pagar: cuándo vence y cuánto es (con su interés).
  final ({LocalDate date, Money amount})? next;

  /// Capital que falta por pagar.
  final Money pending;

  /// Intereses estimados que faltan; `null` o cero a tasa cero.
  final Money? interestLeft;

  @override
  bool get hasNote => concept?.trim().isNotEmpty ?? false;

  @override
  bool get hasNames => false;

  @override
  ShareContent content(ShareOptions options) => (
    heading: 'Compra a cuotas',
    rows: [
      if (options.showNote && hasNote) (label: 'Concepto', value: concept!),
      if (category != null) (label: 'Categoría', value: category!),
      if (purchaseDate case final date?)
        (label: 'Fecha de compra', value: DateLabels.full(date)),
      if (total case final total?)
        (label: 'Valor de la compra', value: _money(total)),
      (label: 'Cuotas pagadas', value: '$paidCount de $count'),
      (label: 'Cuotas que faltan', value: '${count - paidCount}'),
      if (next case final next?)
        (
          label: 'Próxima cuota',
          value: '${_money(next.amount)} · ${DateLabels.full(next.date)}',
        ),
      ..._interestRows(interestLeft),
      (
        label: _hasInterest(interestLeft)
            ? 'Capital que falta'
            : 'Falta por pagar',
        value: pending.isPositive ? _money(pending) : 'Pagada',
      ),
    ],
    listTitle: null,
    list: const [],
  );
}

/// Un préstamo de un banco (D68): cuántas cuotas van y cuántas faltan. Nunca
/// el banco, la cuenta desde la que se paga ni la tasa.
final class LoanShare extends ShareSummary {
  const LoanShare({
    required this.concept,
    required this.principal,
    required this.installment,
    required this.count,
    required this.paidCount,
    required this.next,
    required this.pending,
    this.interestLeft,
  });

  final String concept;
  final Money principal;

  /// La cuota de ahora (capital, intereses y seguro).
  final Money installment;
  final int count;
  final int paidCount;

  /// La próxima cuota: cuándo vence y cuánto es (capital, intereses y
  /// seguro).
  final ({LocalDate date, Money amount})? next;

  /// Capital que se debe.
  final Money pending;

  /// Intereses estimados que faltan; `null` o cero sin intereses.
  final Money? interestLeft;

  @override
  bool get hasNote => concept.trim().isNotEmpty;

  @override
  bool get hasNames => false;

  @override
  ShareContent content(ShareOptions options) {
    final remaining = count - paidCount;
    return (
      heading: 'Préstamo',
      rows: [
        if (options.showNote && hasNote) (label: 'Concepto', value: concept),
        (label: 'Monto prestado', value: _money(principal)),
        if (pending.isPositive)
          (label: 'Valor de la cuota', value: _money(installment)),
        (label: 'Cuotas pagadas', value: '$paidCount de $count'),
        (label: 'Cuotas que faltan', value: '${remaining < 0 ? 0 : remaining}'),
        if (next case final next?)
          (
            label: 'Próxima cuota',
            value: '${_money(next.amount)} · ${DateLabels.full(next.date)}',
          ),
        ..._interestRows(interestLeft),
        (
          label: _hasInterest(interestLeft)
              ? 'Capital que falta'
              : 'Saldo pendiente',
          value: pending.isPositive ? _money(pending) : 'Pagado',
        ),
      ],
      listTitle: null,
      list: const [],
    );
  }
}

String _money(Money m) => MoneyFormatter.format(m.abs());

bool _hasInterest(Money? interest) => interest?.isPositive ?? false;

/// Los intereses que faltan son un estimado: el valor exacto lo da el banco.
List<ShareRow> _interestRows(Money? interest) => [
  if (_hasInterest(interest))
    (
      label: 'Intereses que faltan',
      value: 'unos ${_money(interest!)} (estimado)',
    ),
];

abstract final class ShareRules {
  static const title = 'Resumen Hoymoni';
  static const legend = 'Generado con Hoymoni · No es un comprobante de pago';

  /// Un ajuste de conciliación habla del saldo de una cuenta: no se comparte.
  static bool canShare(TransactionView tx) =>
      tx.type != TransactionType.adjustment;

  /// El resumen de un movimiento: un gasto compartido lleva sus partes; los
  /// demás, sus cinco datos.
  static ShareSummary ofTransaction(TransactionView tx) {
    if (!canShare(tx)) {
      throw ArgumentError('Un ajuste no se comparte');
    }
    final parts = tx.sharedParts;
    if (tx.type == TransactionType.sharedExpense && parts != null) {
      return SharedExpenseShare(
        concept: tx.description,
        date: tx.date,
        total: tx.amount,
        parts: [
          for (final p in parts.where((p) => p.isMine))
            (name: null, share: p.share),
          for (final p in parts.where((p) => !p.isMine))
            (name: p.personName ?? 'Otra persona', share: p.share),
        ],
      );
    }
    return MovementShare(
      type: tx.type.label,
      concept: tx.description,
      category: switch ((tx.categoryEmoji, tx.categoryName)) {
        (final emoji?, final name?) => '$emoji $name',
        (null, final name?) => name,
        _ => null,
      },
      date: tx.date,
      amount: tx.amount,
    );
  }

  /// El resumen de una deuda, con los abonos que se le registraron (de
  /// [movements], los pagos de esta deuda).
  static DebtShare ofDebt(Debt debt, Iterable<TransactionView> movements) {
    final payments = [
      for (final tx in movements)
        if (tx.type == TransactionType.debtPayment &&
            tx.debtLine?.accountId == debt.id)
          (date: tx.date, amount: tx.debtLine!.amount.abs()),
    ]..sort((a, b) => a.date.compareTo(b.date));
    return DebtShare(
      personName: debt.person.name,
      concept: debt.description,
      direction: debt.direction,
      original: debt.total,
      paid: debt.paid,
      payments: payments,
      pending: debt.pending,
    );
  }

  /// Una compra a cuotas, con sus cuotas pagadas y las que faltan.
  static InstallmentShare ofPlan(InstallmentPlanView plan) => InstallmentShare(
    concept: plan.description,
    category: switch ((plan.categoryEmoji, plan.categoryName)) {
      (final emoji?, final name?) => '$emoji $name',
      (null, final name?) => name,
      _ => null,
    },
    purchaseDate: plan.isLegacy ? null : plan.purchaseDate,
    total: plan.isLegacy ? null : plan.total,
    count: plan.count,
    paidCount: plan.paidCount,
    next: switch (plan.nextPending) {
      final next? => (date: next.dueDate, amount: plan.nextAmount),
      null => null,
    },
    pending: plan.pendingPrincipal,
    interestLeft: plan.pendingInterest,
  );

  /// Un préstamo de un banco, con sus cuotas pagadas y las que faltan.
  static LoanShare ofLoan(Loan loan) => LoanShare(
    concept: loan.name,
    principal: loan.terms.principal,
    installment: loan.terms.installment,
    count: loan.installmentCount,
    paidCount: loan.paidCount,
    next: switch (loan.next) {
      final next? => (date: next.dueDate, amount: next.total),
      null => null,
    },
    pending: loan.pending,
    interestLeft: LoanRules.interestOf(loan.schedule, loan.currencyCode),
  );

  /// El texto que se envía: el mismo contenido de la imagen.
  static String text(ShareSummary summary, ShareOptions options) {
    final c = summary.content(options);
    return [
      title,
      c.heading,
      '',
      for (final r in c.rows) '${r.label}: ${r.value}',
      if (c.listTitle != null) ...[
        '',
        '${c.listTitle}:',
        for (final r in c.list) '• ${r.label}: ${r.value}',
      ],
      '',
      legend,
    ].join('\n');
  }
}

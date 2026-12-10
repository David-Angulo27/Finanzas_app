/// Qué es un pago de un préstamo.
enum LoanPaymentKind {
  /// Una cuota del plan: intereses, seguro y capital.
  installment('Cuota'),

  /// Dinero de más que va todo a la deuda.
  extra('Abono a capital');

  const LoanPaymentKind(this.label);

  final String label;
}

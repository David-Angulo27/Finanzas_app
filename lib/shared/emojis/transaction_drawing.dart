import '../../domain/ledger/transaction.dart';
import 'hoymoni_emoji.dart';

/// El dibujo de un movimiento que mueve dinero entre cuentas propias o
/// deudas: no tiene categoría, así que se reconoce por su tipo. `null` en los
/// que se ven con el emoji de su categoría (y en un ajuste, que lleva su
/// propio ícono).
///
/// Lo usan la lista de movimientos y la tabla de Datos, para que los dos
/// muestren siempre el mismo dibujo. Un aporte a ahorros (D101), la alcancía.
HoymoniEmoji? transactionDrawing(
  TransactionType type, {
  bool isSavings = false,
}) => switch (type) {
  TransactionType.transfer when isSavings => HoymoniEmoji.ahorro,
  TransactionType.transfer => HoymoniEmoji.transferencia,
  TransactionType.cardPayment => HoymoniEmoji.cuotaManejo,
  TransactionType.bankLoan ||
  TransactionType.bankLoanPayment ||
  TransactionType.cashAdvance => HoymoniEmoji.banco,
  TransactionType.loan || TransactionType.debtPayment => HoymoniEmoji.prestamo,
  TransactionType.income ||
  TransactionType.expense ||
  TransactionType.cardFee ||
  TransactionType.refund ||
  TransactionType.adjustment ||
  TransactionType.sharedExpense => null,
};

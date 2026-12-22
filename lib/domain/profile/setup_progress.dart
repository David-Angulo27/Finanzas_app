import '../accounts/account.dart';

/// Lo que quedó sin configurar al omitir el recorrido inicial (D95).
abstract final class SetupProgress {
  /// Falta agregar cuentas: solo está el "Efectivo" que trae la app, en cero,
  /// y no hay ningún movimiento. En cuanto se agrega una cuenta, se le pone
  /// saldo o se registra algo, deja de pedirse.
  static bool needsAccounts({
    required List<AccountBalance> balances,
    required int movementCount,
  }) {
    if (movementCount > 0) return false;
    for (final b in balances) {
      if (b.account.kind.isInternal) continue;
      if (b.account.kind != AccountKind.cash) return false;
      if (!b.balance.isZero) return false;
    }
    return true;
  }
}

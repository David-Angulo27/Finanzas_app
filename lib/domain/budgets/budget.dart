import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../core/year_month.dart';
import '../categories/category.dart';
import '../errors.dart';
import '../ledger/transaction.dart';

/// Límite mensual de gasto para una categoría, en una moneda.
final class Budget {
  const Budget({
    required this.id,
    required this.categoryId,
    required this.limit,
    required this.alertPercent,
    this.since,
  });

  final String id;
  final String categoryId;
  final Money limit;

  /// Porcentaje del límite a partir del cual se avisa (1–100).
  final int alertPercent;

  /// Día en que se creó (para los logros, D109).
  final LocalDate? since;
}

final class BudgetInput {
  const BudgetInput({
    required this.categoryId,
    required this.limit,
    this.alertPercent = 80,
  });

  final String categoryId;
  final Money limit;
  final int alertPercent;
}

enum BudgetLevel { ok, warning, exceeded }

/// Estado de un presupuesto en un mes. Lo gastado se DERIVA de los
/// movimientos; nunca se guarda.
final class BudgetStatus {
  const BudgetStatus({
    required this.budget,
    required this.category,
    required this.month,
    required this.spent,
  });

  final Budget budget;
  final Category category;
  final YearMonth month;

  /// Gastado en el mes (positivo).
  final Money spent;

  Money get limit => budget.limit;

  /// Lo que queda; negativo si se pasó del límite.
  Money get remaining => limit - spent;

  /// Porcentaje usado (puede superar 100).
  int get percentUsed => limit.isZero ? 0 : spent.minor * 100 ~/ limit.minor;

  /// Avisa desde el umbral (incluido); "excedido" solo al pasarse del límite.
  BudgetLevel get level {
    if (spent > limit) return BudgetLevel.exceeded;
    if (spent.minor * 100 >= limit.minor * budget.alertPercent) {
      return BudgetLevel.warning;
    }
    return BudgetLevel.ok;
  }

  /// Cuánto se puede gastar por día el resto del mes (incluido [today]),
  /// redondeado hacia abajo a unidades visibles. Cero si ya no queda nada o
  /// [today] no es de este mes.
  Money dailyAllowance(LocalDate today) {
    final days = month.daysLeftFrom(today);
    if (days == 0 || !remaining.isPositive) {
      return Money.zero(limit.currencyCode);
    }
    final unit = limit.currency.visibleUnit;
    return Money(remaining.minor ~/ days ~/ unit * unit, limit.currencyCode);
  }
}

abstract final class BudgetRules {
  /// Tipos de operación que cuentan en el presupuesto: gastos y cargos de
  /// tarjeta (suman) y devoluciones (restan, en el mes en que se reciben).
  /// Transferencias, pagos de tarjeta, préstamos y ajustes no son gasto.
  static const spendingTypes = {
    TransactionType.expense,
    TransactionType.cardFee,
    TransactionType.refund,
    TransactionType.sharedExpense,
    // Solo sus intereses y seguro.
    TransactionType.bankLoanPayment,
  };

  static void validate(BudgetInput input, Category? category) {
    if (category == null) {
      throw const DomainException('Selecciona una categoría.');
    }
    if (category.kind != CategoryKind.expense) {
      throw const DomainException(
        'Los presupuestos son para categorías de gasto.',
      );
    }
    if (!input.limit.isPositive) {
      throw const DomainException('El límite debe ser mayor que cero.');
    }
    if (input.alertPercent < 1 || input.alertPercent > 100) {
      throw const DomainException('El aviso debe estar entre 1 % y 100 %.');
    }
  }

  /// Gastado en [month] en la categoría y moneda indicadas.
  ///
  /// Una compra a cuotas cuenta completa en el mes de la compra: ese día se
  /// hizo el gasto (las cuotas son la forma de pagar la deuda).
  static Money spent(
    Iterable<TransactionView> transactions, {
    required String categoryId,
    required String currencyCode,
    required YearMonth month,
  }) {
    var total = Money.zero(currencyCode);
    for (final t in transactions) {
      if (t.categoryId != categoryId ||
          !spendingTypes.contains(t.type) ||
          !month.contains(t.date)) {
        continue;
      }
      final effect = t.effect;
      if (effect.currencyCode != currencyCode) continue;
      total -= effect;
      // El cuatro por mil no es de la categoría (D106).
      if (t.gmf case final gmf?) total -= gmf;
    }
    return total;
  }

  /// Estado de todos los presupuestos en [month], de mayor a menor uso.
  static List<BudgetStatus> statuses({
    required Iterable<Budget> budgets,
    required Map<String, Category> categories,
    required Iterable<TransactionView> transactions,
    required YearMonth month,
  }) {
    final list = [
      for (final b in budgets)
        if (categories[b.categoryId] case final category?)
          BudgetStatus(
            budget: b,
            category: category,
            month: month,
            spent: spent(
              transactions,
              categoryId: b.categoryId,
              currencyCode: b.limit.currencyCode,
              month: month,
            ),
          ),
    ];
    return list..sort((a, b) => b.percentUsed.compareTo(a.percentUsed));
  }
}

abstract interface class BudgetRepository {
  Stream<List<Budget>> watchAll();

  Future<String> create(BudgetInput input);

  Future<void> update(String id, BudgetInput input);

  /// Un presupuesto es configuración, no historial: se puede eliminar.
  Future<void> delete(String id);
}

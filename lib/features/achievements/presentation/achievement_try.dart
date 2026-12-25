import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../domain/achievements/achievement.dart';
import '../../transactions/presentation/transaction_editor.dart';

/// "Probar" en los logros de Descubre Hoymoni (D111): dónde se usa cada
/// función, con una pista corta. Los de hábitos no tienen: se ganan con el
/// tiempo.
abstract final class AchievementTry {
  static bool canTry(Achievement a) => a.group == AchievementGroup.discover;

  /// Cómo se gana, para quien aún no lo tiene.
  static String? tip(Achievement a) => switch (a) {
    Achievement.scanned => 'En un gasto nuevo, toca el ícono del QR.',
    Achievement.captured => 'Activa la captura y confirma lo que llegue.',
    Achievement.autopilot => 'Agrega un arriendo, un servicio o tu sueldo.',
    Achievement.withPlan => 'Pon un límite a una categoría del mes.',
    Achievement.reconciled => 'En una cuenta, toca Conciliar con el extracto.',
    Achievement.withFriends => 'Anota lo que te deben o un gasto a medias.',
    Achievement.withReceipt =>
      'En un gasto, en Comprobantes, toma una foto o elige un archivo.',
    Achievement.locked => 'En Seguridad, activa Bloquear con PIN.',
    Achievement.oneTap =>
      'Pon el widget "Gastos de hoy" o usa un acceso directo de Ajustes.',
    Achievement.inCalendar =>
      'Abre un pago que se repite y toca Agregar al calendario.',
    Achievement.sheetReady => 'Conecta Google Sheets o exporta desde Datos.',
    Achievement.shared => 'Abre un movimiento o una deuda y toca Compartir.',
    _ => null,
  };

  /// Abre donde se usa la función.
  static void open(BuildContext context, Achievement a) {
    switch (a) {
      case Achievement.scanned:
        unawaited(showTransactionEditor(context, scan: true));
      case Achievement.withReceipt:
        unawaited(showTransactionEditor(context));
      case Achievement.captured:
        context.go(Routes.detected);
      case Achievement.autopilot || Achievement.inCalendar:
        context.go(Routes.recurring);
      case Achievement.withPlan:
        context.go(Routes.budgets);
      case Achievement.reconciled:
        context.go(Routes.accounts);
      case Achievement.withFriends:
        context.go(Routes.people);
      case Achievement.locked:
        context.go(Routes.security);
      case Achievement.oneTap:
        context.go(Routes.settings);
      case Achievement.sheetReady:
        context.go(Routes.sheets);
      case Achievement.shared:
        context.go(Routes.transactions);
      case Achievement.firstStep ||
          Achievement.dataSafe ||
          Achievement.fullMonth ||
          Achievement.allClear ||
          Achievement.withinBudget ||
          Achievement.greenMonth ||
          Achievement.firstSaving ||
          Achievement.debtCleared:
        break;
    }
  }

  /// El siguiente por descubrir: el primero de Descubre Hoymoni que falta;
  /// si ya están todos, el primero de hábitos que falta. `null` si los tiene
  /// todos.
  static Achievement? next(Set<Achievement> earned) {
    for (final group in AchievementGroup.values.reversed) {
      for (final a in Achievement.of(group)) {
        if (!earned.contains(a)) return a;
      }
    }
    return null;
  }
}

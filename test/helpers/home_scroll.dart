import 'package:finanzas_app/features/home/presentation/home_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Desplaza el inicio hasta que [finder] se vea. El inicio de Hoymoni tiene
/// arriba la tarjeta del saldo, los accesos rápidos y la dona, así que las
/// secciones de abajo (cuentas, tarjetas, movimientos) empiezan fuera de la
/// pantalla y la lista solo las construye al acercarse.
Future<void> showOnHome(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    200,
    scrollable: find
        .descendant(
          of: find.byType(HomePage),
          matching: find.byType(Scrollable),
        )
        .first,
  );
  await tester.pumpAndSettle();
}

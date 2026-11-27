import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/empty_state.dart';

/// Modo aplicación: registro y consulta de movimientos (Fases 2 y 5).
class TransactionsPage extends StatelessWidget {
  const TransactionsPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Movimientos')),
    body: const EmptyState(
      icon: Icons.receipt_long_outlined,
      title: 'Sin movimientos',
      message:
          'Ingresos, gastos y transferencias se registran aquí a partir de '
          'la Fase 2.',
    ),
  );
}

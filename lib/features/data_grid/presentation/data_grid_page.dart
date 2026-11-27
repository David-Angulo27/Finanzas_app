import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/empty_state.dart';

/// Modo datos: vista tipo hoja de cálculo sobre la misma base de datos que el
/// modo aplicación (Fase 6).
class DataGridPage extends StatelessWidget {
  const DataGridPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Datos')),
    body: const EmptyState(
      icon: Icons.table_chart_outlined,
      title: 'Vista de tabla',
      message:
          'Aquí podrás ver, ordenar, filtrar y editar tus movimientos como '
          'en una hoja de cálculo (Fase 6).',
    ),
  );
}

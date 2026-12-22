import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_shapes.dart';
import '../../app/theme/report_chart_colors.dart';
import 'cached_shadow.dart';

/// Tarjeta de los gráficos de Informes (D80), también usada por los
/// presupuestos (D91): su fondo y su sombra suave.
///
/// Liviana al deslizar: la sombra ya va difuminada como imagen
/// ([CachedShadow]) y no recorta su contenido, que va con margen y nunca
/// llega a las esquinas. Si se toca, el destello sí se recorta a las
/// esquinas, pero solo mientras dura.
class ChartCard extends StatelessWidget {
  const ChartCard({required this.child, this.onTap, super.key});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = ReportChartColors.of(context);
    return CachedShadow(
      shadows: colors.cardShadow,
      radius: AppRadii.card,
      child: Card(
        color: colors.card,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.none,
        child: onTap == null
            ? child
            : InkWell(
                onTap: onTap,
                borderRadius: const BorderRadius.all(
                  Radius.circular(AppRadii.card),
                ),
                child: child,
              ),
      ),
    );
  }
}

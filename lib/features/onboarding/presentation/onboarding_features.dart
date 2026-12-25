import 'package:material_ui/material_ui.dart';

import '../../../app/theme/onboarding_palette.dart';
import '../../../data/io/table_file.dart';
import '../../capture/presentation/capture_intro.dart';
import 'onboarding_art.dart';
import 'onboarding_hero.dart';
import 'onboarding_setup.dart';
import 'onboarding_widgets.dart';

/// Lo que hace Hoymoni, en seis pantallas por tema (D110), después de la
/// bienvenida: cada una con su ilustración, el avatar (con el teléfono o el
/// trofeo donde tienen que ver) y pocas funciones en frases cortas. Si no
/// caben, se deslizan hacia abajo; "Siguiente" queda al pie.
///
/// Solo funciones que ya funcionan en la app.
abstract final class OnboardingFeatures {
  static int get count => _all.length;

  /// La pantalla del paso [step].
  static Widget step(int step) {
    final feature = _all[step - OnboardingSteps.firstFeature];
    return OnboardingStep(
      step: step,
      art: feature.art,
      children: [
        StepTitle(feature.title),
        StepText(feature.text),
        const SizedBox(height: 4),
        for (final tile in feature.tiles) tile,
      ],
    );
  }

  /// Los títulos, en orden (para las pruebas).
  static List<String> get titles => [for (final f in _all) f.title];

  static final _all = [
    const _Feature(
      title: 'Registra sin escribir',
      text: 'Tu teléfono lo lee por ti.',
      art: CaptureArt(),
      tiles: [
        FeatureTile(
          icon: Icons.sms_outlined,
          title: 'SMS de tu banco',
          text: 'Tus compras llegan solas a "Por confirmar".',
        ),
        FeatureTile(
          icon: Icons.qr_code_scanner,
          title: 'Factura con QR',
          text: 'Escanéala y queda registrada.',
        ),
        FeatureTile(
          icon: Icons.receipt_long_outlined,
          title: 'Recibos y pantallazos',
          text: 'De un ticket, Nequi o Daviplata.',
        ),
      ],
    ),
    const _Feature(
      title: 'Nunca olvides un pago',
      text: 'Te avisamos antes de que venza.',
      art: PaymentsArt(),
      tiles: [
        FeatureTile(
          icon: Icons.event_repeat_outlined,
          title: 'Pagos que se repiten',
          text: 'Arriendo, servicios y suscripciones.',
        ),
        FeatureTile(
          icon: Icons.calendar_month_outlined,
          title: 'En tu calendario',
          text: 'Agrégalos a Google Calendar.',
        ),
        FeatureTile(
          icon: Icons.credit_card,
          title: 'Préstamos y tarjetas',
          text: 'Cuotas, cortes y avances al día.',
        ),
      ],
    ),
    const _Feature(
      title: 'Entiende tu dinero',
      text: 'Mira a dónde se va, de un vistazo.',
      art: SpendingArt(),
      tiles: [
        FeatureTile(
          icon: Icons.donut_large,
          title: 'Presupuestos e informes',
          text: 'Cuánto te queda en cada categoría.',
        ),
        FeatureTile(
          icon: Icons.people_outline,
          title: 'Deudas con personas',
          text: 'Quién te debe y a quién le debes.',
        ),
        FeatureTile(
          icon: Icons.ios_share,
          title: 'Comparte un resumen',
          text: 'Sin tus saldos ni tus cuentas.',
        ),
      ],
    ),
    const _Feature(
      title: 'Más control',
      text: 'Para cada forma de manejar tu dinero.',
      art: ControlArt(),
      tiles: [
        FeatureTile(
          icon: Icons.currency_exchange,
          title: '28 monedas',
          text: 'Con tasas de referencia automáticas.',
        ),
        FeatureTile(
          icon: Icons.savings_outlined,
          title: 'Ahorro fijo y bolsillos',
          text: 'Aparta cada mes y separa tu tarjeta débito.',
        ),
        FeatureTile(
          icon: Icons.percent,
          title: 'Cuatro por mil',
          text: 'Si quieres, lo calcula en tus pesos.',
        ),
      ],
    ),
    _Feature(
      title: 'Siempre a mano y seguro',
      text: 'Tus datos viven en tu teléfono.',
      art: const BackupArt(),
      tiles: [
        const FeatureTile(
          icon: Icons.widgets_outlined,
          title: 'Widget y acceso directo',
          text: 'Tus gastos de hoy y "Agregar gasto" en un toque.',
        ),
        const FeatureTile(
          icon: Icons.cloud_done_outlined,
          title: 'Copias cifradas',
          text: 'En tu Google Drive. Sin internet también funciona.',
        ),
        FeatureTile(
          icon: Icons.table_chart_outlined,
          title: 'Google Sheets y Excel',
          // .xls no se puede leer: no se promete.
          text:
              'Exporta tus movimientos o impórtalos '
              '(${TableFile.formats.map((f) => f.toUpperCase()).join(', ')}).',
        ),
      ],
    ),
    const _Feature(
      title: 'Gana logros',
      text: 'Celebran tus buenos hábitos y te muestran lo que puedes hacer.',
      art: AchievementsArt(),
      tiles: [
        FeatureTile(
          icon: Icons.emoji_events_outlined,
          title: 'Hábitos y descubrimientos',
          text: 'Como un mes en verde o tu primera factura con QR.',
        ),
        FeatureTile(
          icon: Icons.celebration_outlined,
          title: 'Una sola celebración',
          text: 'Tu avatar te lo cuenta en Inicio.',
        ),
      ],
    ),
  ];
}

final class _Feature {
  const _Feature({
    required this.title,
    required this.text,
    required this.art,
    required this.tiles,
  });

  final String title;
  final String text;
  final Widget art;
  final List<FeatureTile> tiles;
}

/// Una función: ícono en un círculo blanco, nombre y una frase corta.
class FeatureTile extends StatelessWidget {
  const FeatureTile({
    required this.icon,
    required this.title,
    required this.text,
    super.key,
  });

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        padding: const EdgeInsets.fromLTRB(12, 12, 16, 12),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: const BoxDecoration(
                color: OnboardingPalette.chosen,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, size: 24, color: OnboardingPalette.onChosen),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: OnboardingPalette.on,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    text,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: OnboardingPalette.on,
                      height: 1.3,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/finance_colors.dart';
import '../../../app/theme/onboarding_palette.dart';
import '../../../app/theme/palette.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../../shared/widgets/charts.dart';
import '../../profile/avatar/avatar_3d.dart';
import 'onboarding_widgets.dart';

/// Ilustraciones del recorrido inicial (D57, D65): tarjetas e íconos que van
/// al lado del avatar. Todo se dibuja en la app: no suma imágenes al APK.

/// Ilustración con nombre para el lector de pantalla, del ancho [width] y
/// reducida si no cabe.
class StepArt extends StatelessWidget {
  const StepArt({
    required this.label,
    required this.width,
    required this.child,
    super.key,
  });

  final String label;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    image: true,
    excludeSemantics: true,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: SizedBox(
        width: width,
        // La letra grande se lee en los textos del paso; aquí solo es dibujo.
        child: MediaQuery.withNoTextScaling(child: child),
      ),
    ),
  );
}

/// Tres trazos de "brillo" alrededor de algo, como en la referencia.
class Sparks extends StatelessWidget {
  const Sparks({this.size = 34, this.mirror = false, super.key});

  final double size;
  final bool mirror;

  @override
  Widget build(BuildContext context) => Transform.flip(
    flipX: mirror,
    child: CustomPaint(
      size: Size.square(size),
      painter: const _SparksPainter(OnboardingPalette.on),
    ),
  );
}

class _SparksPainter extends CustomPainter {
  const _SparksPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.width * 0.11
      ..strokeCap = StrokeCap.round;
    final origin = Offset(size.width, size.height);
    for (final angle in const [-150.0, -120.0, -90.0]) {
      final a = angle * math.pi / 180;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        origin + dir * size.width * 0.45,
        origin + dir * size.width * 0.9,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_SparksPainter old) => old.color != color;
}

/// La "G" de Google para el botón de inicio de sesión.
class GoogleMark extends StatelessWidget {
  const GoogleMark({this.size = 22, super.key});

  final double size;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size.square(size), painter: const _GooglePainter());
}

class _GooglePainter extends CustomPainter {
  const _GooglePainter();

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.width * 0.2;
    final radius = (size.width - stroke) / 2;
    final center = size.center(Offset.zero);
    final rect = Rect.fromCircle(center: center, radius: radius);
    Paint arc(Color color) => Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    const deg = math.pi / 180;
    canvas
      ..drawArc(rect, 0, 45 * deg, false, arc(AppPalette.googleBlue))
      ..drawArc(rect, 45 * deg, 105 * deg, false, arc(AppPalette.googleGreen))
      ..drawArc(rect, 150 * deg, 60 * deg, false, arc(AppPalette.googleYellow))
      ..drawArc(rect, 210 * deg, 105 * deg, false, arc(AppPalette.googleRed))
      ..drawRect(
        Rect.fromLTRB(
          center.dx,
          center.dy - stroke / 2,
          center.dx + radius + stroke / 2,
          center.dy + stroke / 2,
        ),
        Paint()..color = AppPalette.googleBlue,
      );
  }

  @override
  bool shouldRepaint(_GooglePainter old) => false;
}

/// Insignia redonda con sombra suave (objeto que "sostiene" el personaje).
class Badge3d extends StatelessWidget {
  const Badge3d({
    required this.child,
    this.size = 56,
    this.color,
    this.circle = true,
    super.key,
  });

  final Widget child;
  final double size;
  final Color? color;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color ?? scheme.surfaceContainerLowest,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(size * 0.24),
        boxShadow: [_softShadow(scheme)],
      ),
      child: child,
    );
  }
}

BoxShadow _softShadow(ColorScheme scheme) => BoxShadow(
  color: scheme.shadow.withValues(alpha: 0.10),
  blurRadius: 14,
  offset: const Offset(0, 5),
);

/// Tarjeta pequeña: ícono en su recuadro, nombre y valor.
class MiniCard extends StatelessWidget {
  const MiniCard({
    required this.icon,
    required this.tint,
    required this.label,
    required this.value,
    this.valueColor,
    super.key,
  });

  final IconData icon;
  final Color tint;
  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      padding: const EdgeInsets.fromLTRB(10, 9, 10, 9),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLowest,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [_softShadow(scheme)],
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: tint.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 20, color: tint),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: valueColor,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

String _cop(int major) => MoneyFormatter.format(Money.major(major, 'COP'));

/// Tarjetas con un objeto en la esquina del lado del avatar.
class _Cards extends StatelessWidget {
  const _Cards({
    required this.label,
    required this.prop,
    required this.cards,
    this.propOnRight = false,
  });

  final String label;
  final Widget prop;
  final List<Widget> cards;
  final bool propOnRight;

  @override
  Widget build(BuildContext context) => StepArt(
    label: label,
    width: 226,
    child: Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 38),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Column(mainAxisSize: MainAxisSize.min, children: cards),
          Positioned(
            bottom: -36,
            left: propOnRight ? null : -10,
            right: propOnRight ? -10 : null,
            child: prop,
          ),
        ],
      ),
    ),
  );
}

/// Paso 1: los otros tres personajes, junto al avatar del recorrido. Cada
/// uno se va a su propia velocidad.
class WelcomeArt extends StatelessWidget {
  const WelcomeArt({super.key});

  static const _others = [
    (AvatarStyle.femaleStraight, 0.13, 0.78, 0.25),
    (AvatarStyle.maleCurly, 0.63, 0.82, -0.15),
    (AvatarStyle.femaleCurly, 0.87, 0.76, -0.3),
  ];

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Los cuatro personajes de Hoymoni',
    image: true,
    excludeSemantics: true,
    child: LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return Stack(
          clipBehavior: Clip.none,
          children: [
            const Positioned(left: 14, top: 0, child: Sparks()),
            const Positioned(right: 14, top: 0, child: Sparks(mirror: true)),
            for (final (i, (style, x, scale, yaw)) in _others.indexed)
              Positioned(
                left: size.width * x - size.height * scale * 0.33,
                bottom: size.height * 0.02,
                width: size.height * scale * 0.66,
                height: size.height * scale,
                child: Drift(
                  step: 0,
                  distance: 60 + i * 110,
                  child: Avatar3d(
                    config: AvatarConfig.of(style),
                    framing: AvatarFraming.full,
                    pose: AvatarPose(yaw: yaw),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

/// Paso 2: la "G" de Google y el teléfono.
class GoogleArt extends StatelessWidget {
  const GoogleArt({super.key});

  @override
  Widget build(BuildContext context) => const StepArt(
    label: 'Un teléfono y el logo de Google',
    width: 130,
    child: SizedBox(
      height: 150,
      child: Stack(
        children: [
          Positioned(
            right: 10,
            top: 14,
            child: Badge3d(size: 78, child: GoogleMark(size: 42)),
          ),
          Positioned(
            left: 4,
            bottom: 12,
            child: Badge3d(
              size: 56,
              circle: false,
              color: AppPalette.ink,
              child: Icon(
                Icons.smartphone,
                size: 34,
                color: OnboardingPalette.on,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Paso 3: flechas para cambiar de personaje y, entre ellas, el avatar, que
/// se gira arrastrando.
class AvatarStage extends StatelessWidget {
  const AvatarStage({
    required this.onCycle,
    required this.onTurn,
    required this.onTurnEnd,
    required this.onTap,
    super.key,
  });

  final ValueChanged<int> onCycle;
  final ValueChanged<double> onTurn;
  final VoidCallback onTurnEnd;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Center(
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _arrow('avatar-previous', Icons.chevron_left, 'Avatar anterior', -1),
          Expanded(
            child: Semantics(
              label: 'Vista previa del avatar. Arrastra para girarlo.',
              image: true,
              child: GestureDetector(
                key: const Key('avatar-preview'),
                behavior: HitTestBehavior.opaque,
                excludeFromSemantics: true,
                onTap: onTap,
                onDoubleTap: onTurnEnd,
                onHorizontalDragUpdate: (d) => onTurn(d.delta.dx * 0.014),
              ),
            ),
          ),
          _arrow('avatar-next', Icons.chevron_right, 'Avatar siguiente', 1),
        ],
      ),
    ),
  );

  Widget _arrow(String key, IconData icon, String tooltip, int by) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Center(
      child: IconButton(
        key: Key(key),
        tooltip: tooltip,
        onPressed: () => onCycle(by),
        style: IconButton.styleFrom(
          backgroundColor: OnboardingPalette.on,
          foregroundColor: AppPalette.ink,
          minimumSize: const Size.square(48),
        ),
        icon: Icon(icon),
      ),
    ),
  );
}

/// Paso 4: cuentas, billeteras y tarjetas.
class AccountsArt extends StatelessWidget {
  const AccountsArt({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final finance = FinanceColors.of(context);
    return _Cards(
      label:
          'Ejemplo: efectivo, Bancolombia, Nequi y una tarjeta de crédito '
          'con sus saldos',
      prop: Badge3d(
        size: 50,
        circle: false,
        color: scheme.inverseSurface,
        child: Icon(
          Icons.laptop_chromebook,
          size: 30,
          color: scheme.onInverseSurface,
        ),
      ),
      cards: [
        MiniCard(
          icon: Icons.payments_outlined,
          tint: finance.income,
          label: 'Efectivo',
          value: _cop(350000),
        ),
        MiniCard(
          icon: Icons.account_balance_outlined,
          tint: scheme.secondary,
          label: 'Bancolombia',
          value: _cop(1200000),
        ),
        MiniCard(
          icon: Icons.phone_android_outlined,
          tint: scheme.primary,
          label: 'Nequi',
          value: _cop(500000),
        ),
        MiniCard(
          icon: Icons.credit_card,
          tint: finance.expense,
          label: 'Tarjeta de crédito',
          value: '-${_cop(320000)}',
          valueColor: finance.debt,
        ),
      ],
    );
  }
}

/// Paso 5: ingreso, gasto y transferencia.
class MovementsArt extends StatelessWidget {
  const MovementsArt({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final finance = FinanceColors.of(context);
    return _Cards(
      label: 'Ejemplo: un ingreso, un gasto y una transferencia',
      propOnRight: true,
      prop: Badge3d(
        size: 50,
        circle: false,
        child: Icon(Icons.receipt_long, size: 28, color: scheme.primary),
      ),
      cards: [
        MiniCard(
          icon: Icons.arrow_upward,
          tint: finance.income,
          label: 'Ingreso',
          value: '+${_cop(1500000)}',
          valueColor: finance.income,
        ),
        MiniCard(
          icon: Icons.arrow_downward,
          tint: finance.expense,
          label: 'Gasto',
          value: '-${_cop(235000)}',
          valueColor: finance.expense,
        ),
        MiniCard(
          icon: Icons.swap_horiz,
          tint: scheme.secondary,
          label: 'Transferencia',
          value: _cop(100000),
        ),
      ],
    );
  }
}

/// Paso 6: un pago planificado con su recordatorio (no se descuenta solo).
class PaymentsArt extends StatelessWidget {
  const PaymentsArt({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final finance = FinanceColors.of(context);
    return _Cards(
      label: 'Ejemplo: pago planificado de internet que vence el 15 de mayo',
      prop: Badge3d(
        size: 46,
        child: Icon(
          Icons.notifications_active,
          size: 26,
          color: finance.warning,
        ),
      ),
      cards: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [_softShadow(scheme)],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.event, size: 20, color: finance.expense),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      'Pago planificado',
                      style: theme.textTheme.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const Divider(height: 18),
              Text(
                'Internet',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'Vence: 15 may',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                _cop(95000),
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Paso 7: dona de gastos por categoría.
class SpendingArt extends StatelessWidget {
  const SpendingArt({super.key});

  // De mayor a menor, como la dona del inicio.
  static const _slices = [
    ('Otros', 35),
    ('Alimentación', 32),
    ('Transporte', 18),
    ('Hogar', 15),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final donut = FinanceColors.of(context).donut;
    return _Cards(
      label:
          'Ejemplo de gastos por categoría: otros 35 %, alimentación 32 %, '
          'transporte 18 %, hogar 15 %',
      propOnRight: true,
      prop: Badge3d(
        size: 50,
        circle: false,
        color: scheme.inverseSurface,
        child: Icon(Icons.bar_chart, size: 30, color: scheme.onInverseSurface),
      ),
      cards: [
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerLowest,
            borderRadius: BorderRadius.circular(18),
            boxShadow: [_softShadow(scheme)],
          ),
          child: Column(
            children: [
              DonutChart(
                size: 92,
                semanticsLabel: '',
                center: const SizedBox.shrink(),
                slices: [
                  for (var i = 0; i < _slices.length; i++)
                    DonutSlice(
                      color: donut[i],
                      amount: Money.major(_slices[i].$2, 'COP'),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              for (var i = 0; i < _slices.length; i++)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1.5),
                  child: Row(
                    children: [
                      Container(
                        width: 9,
                        height: 9,
                        decoration: BoxDecoration(
                          color: donut[i],
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _slices[i].$1,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium,
                        ),
                      ),
                      Text(
                        '${_slices[i].$2} %',
                        style: theme.textTheme.labelMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Paso 9: hoja de cálculo → Hoymoni, con los formatos que se leen.
class ImportArt extends StatelessWidget {
  const ImportArt({required this.formats, super.key});

  final List<String> formats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return StepArt(
      label:
          'Una hoja de cálculo pasa a Hoymoni. Formatos: '
          '${formats.join(', ')}',
      width: 226,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Badge3d(
                size: 84,
                circle: false,
                color: FinanceColors.of(context).income,
                child: Icon(
                  Icons.grid_on_rounded,
                  size: 46,
                  color: scheme.onPrimary,
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 34,
                  color: OnboardingPalette.on,
                ),
              ),
              Badge3d(
                size: 84,
                circle: false,
                child: Image.asset(
                  'assets/brand/logo.png',
                  width: 56,
                  height: 56,
                ),
              ),
            ],
          ),
          const SizedBox(height: 22),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final f in formats)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: OnboardingPalette.on,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    f,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.primary,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Paso 10: copia cifrada desde el teléfono o el computador, y sin internet.
class BackupArt extends StatelessWidget {
  const BackupArt({super.key});

  @override
  Widget build(BuildContext context) => StepArt(
    label:
        'Teléfono y computador con una copia de seguridad protegida, '
        'y un aviso de sin conexión',
    width: 210,
    child: SizedBox(
      height: 190,
      child: Stack(
        children: [
          const Positioned(left: 0, top: 2, child: Sparks(size: 28)),
          const Positioned(
            left: 30,
            top: 0,
            child: Stack(
              alignment: Alignment(0, 0.25),
              children: [
                Icon(Icons.cloud, size: 108, color: OnboardingPalette.on),
                Icon(Icons.lock, size: 34, color: AppPalette.leaf),
              ],
            ),
          ),
          const Positioned(
            left: 0,
            bottom: 0,
            child: Icon(
              Icons.laptop_chromebook,
              size: 96,
              color: AppPalette.ink,
            ),
          ),
          const Positioned(
            left: 92,
            bottom: 4,
            child: Icon(Icons.smartphone, size: 66, color: AppPalette.ink),
          ),
          Positioned(
            right: 0,
            top: 56,
            child: Badge3d(
              size: 70,
              child: Icon(
                Icons.wifi_off_rounded,
                size: 38,
                color: FinanceColors.of(context).expense,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Paso 11: escudo con candado.
class SecurityArt extends StatelessWidget {
  const SecurityArt({super.key});

  @override
  Widget build(BuildContext context) {
    final finance = FinanceColors.of(context);
    return StepArt(
      label: 'Escudo con candado',
      width: 190,
      child: SizedBox(
        height: 190,
        child: Stack(
          alignment: Alignment.center,
          children: [
            const Positioned(left: 0, top: 0, child: Sparks()),
            const Positioned(right: 0, top: 0, child: Sparks(mirror: true)),
            const Icon(Icons.shield, size: 178, color: OnboardingPalette.on),
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [finance.heroEnd, finance.heroStart],
              ).createShader(bounds),
              child: const Icon(Icons.shield, size: 154),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Icon(Icons.lock, size: 52, color: finance.onHero),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/finance_colors.dart';
import '../../../app/theme/palette.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../../shared/widgets/charts.dart';
import '../../profile/avatar/voxel_avatar.dart';
import 'onboarding_widgets.dart';

/// Ilustraciones del recorrido inicial (D57). Todo se dibuja con los
/// avatares voxel que ya tiene la app (mismos peinados y colores, sin
/// opciones nuevas) y con íconos: no suma imágenes al APK. Son estáticas:
/// solo aparecen con el fundido del paso.

/// Personajes de las ilustraciones: combinaciones que ya existen.
abstract final class Cast {
  static const curly = AvatarConfig(
    style: AvatarStyle.maleCurly,
    skinTone: 2,
    hairColor: 1,
    eyeColor: 0,
  );
  static const long = AvatarConfig(
    style: AvatarStyle.femaleLong,
    skinTone: 1,
    hairColor: 0,
    eyeColor: 0,
  );
  static const straight = AvatarConfig(
    style: AvatarStyle.maleStraight,
    skinTone: 3,
    hairColor: 0,
    eyeColor: 0,
  );
  static const bun = AvatarConfig(
    style: AvatarStyle.femaleShort,
    skinTone: 4,
    hairColor: 0,
    eyeColor: 0,
  );
  static const all = [curly, long, straight, bun];
}

/// Un personaje de busto, estático.
class Character extends StatelessWidget {
  const Character(this.config, {this.size = 140, super.key});

  final AvatarConfig config;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: VoxelAvatar(config: config, framing: AvatarFraming.figure),
  );
}

/// Ilustración con nombre para el lector de pantalla y su propia capa de
/// pintura (no se repinta con el resto del paso).
class StepArt extends StatelessWidget {
  const StepArt({required this.label, required this.child, super.key});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    label: label,
    image: true,
    excludeSemantics: true,
    child: RepaintBoundary(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: child,
      ),
    ),
  );
}

/// Composición de tamaño fijo ([width] × [height]) que se escala entera
/// según [ArtScale], sin pasarse del ancho disponible.
class _Scaled extends StatelessWidget {
  const _Scaled({
    required this.width,
    required this.height,
    required this.child,
  });

  final double width;
  final double height;
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: height * ArtScale.of(context),
    child: FittedBox(
      child: SizedBox(width: width, height: height, child: child),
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
      painter: _SparksPainter(Theme.of(context).colorScheme.primary),
    ),
  );
}

class _SparksPainter extends CustomPainter {
  _SparksPainter(this.color);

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

/// Personaje a la izquierda (con un objeto) y tarjetas a la derecha.
class _CharacterWithCards extends StatelessWidget {
  const _CharacterWithCards({
    required this.config,
    required this.prop,
    required this.cards,
  });

  final AvatarConfig config;
  final Widget prop;
  final List<Widget> cards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = math.min(
        160 * ArtScale.of(context),
        constraints.maxWidth * 0.42,
      );
      return Row(
        children: [
          SizedBox(
            width: size,
            height: size * 1.15,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                const Positioned(left: 0, top: 0, child: Sparks(size: 30)),
                Positioned.fill(
                  top: size * 0.15,
                  child: Character(config, size: size),
                ),
                Positioned(right: 0, bottom: 0, child: prop),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(mainAxisSize: MainAxisSize.min, children: cards),
          ),
        ],
      );
    },
  );
}

/// Paso 1: los cuatro personajes juntos.
class WelcomeArt extends StatelessWidget {
  const WelcomeArt({super.key});

  @override
  Widget build(BuildContext context) => StepArt(
    label: 'Cuatro personajes de Hoymoni con buzo verde',
    child: LayoutBuilder(
      builder: (context, constraints) {
        // Cuatro personajes que se montan un poco entre sí.
        final size = math.min(
          150 * ArtScale.of(context),
          constraints.maxWidth / 3.2,
        );
        return SizedBox(
          height: size * 1.3,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              const Positioned(left: 8, top: 0, child: Sparks()),
              const Positioned(right: 8, top: 0, child: Sparks(mirror: true)),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final config in Cast.all)
                    Align(
                      widthFactor: 0.74,
                      heightFactor: 1,
                      child: Character(config, size: size),
                    ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Paso 2: personaje con su teléfono y la "G" de Google.
class GoogleArt extends StatelessWidget {
  const GoogleArt({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return StepArt(
      label: 'Personaje con su teléfono y el logo de Google',
      child: _Scaled(
        width: 230,
        height: 170,
        child: Stack(
          children: [
            const Positioned(
              left: 20,
              bottom: 0,
              child: Character(Cast.curly, size: 160),
            ),
            const Positioned(
              right: 14,
              top: 6,
              child: Badge3d(size: 62, child: GoogleMark(size: 32)),
            ),
            Positioned(
              left: 128,
              bottom: 8,
              child: Badge3d(
                size: 46,
                circle: false,
                color: scheme.inverseSurface,
                child: Icon(
                  Icons.smartphone,
                  size: 28,
                  color: scheme.onInverseSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paso 4: cuentas, billeteras y tarjetas.
class AccountsArt extends StatelessWidget {
  const AccountsArt({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final finance = FinanceColors.of(context);
    return StepArt(
      label:
          'Ejemplo: efectivo, Bancolombia, Nequi y una tarjeta de crédito '
          'con sus saldos',
      child: _CharacterWithCards(
        config: Cast.bun,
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
      ),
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
    return StepArt(
      label: 'Ejemplo: un ingreso, un gasto y una transferencia',
      child: _CharacterWithCards(
        config: Cast.straight,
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
      ),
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
    return StepArt(
      label: 'Ejemplo: pago planificado de internet que vence el 15 de mayo',
      child: _CharacterWithCards(
        config: Cast.long,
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
      ),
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
    return StepArt(
      label:
          'Ejemplo de gastos por categoría: otros 35 %, alimentación 32 %, '
          'transporte 18 %, hogar 15 %',
      child: _CharacterWithCards(
        config: Cast.curly,
        prop: Badge3d(
          size: 50,
          circle: false,
          color: scheme.inverseSurface,
          child: Icon(
            Icons.bar_chart,
            size: 30,
            color: scheme.onInverseSurface,
          ),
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
      ),
    );
  }
}

/// Paso 8: hoja de cálculo → Hoymoni, con los formatos que se leen.
class ImportArt extends StatelessWidget {
  const ImportArt({required this.formats, super.key});

  final List<String> formats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final finance = FinanceColors.of(context);
    return StepArt(
      label:
          'Una hoja de cálculo pasa a Hoymoni. Formatos: '
          '${formats.join(', ')}',
      child: Column(
        children: [
          _Scaled(
            width: 260,
            height: 96,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Badge3d(
                  size: 92,
                  circle: false,
                  color: finance.income,
                  child: Icon(
                    Icons.grid_on_rounded,
                    size: 50,
                    color: scheme.onPrimary,
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    size: 38,
                    color: scheme.primary,
                  ),
                ),
                Badge3d(
                  size: 92,
                  circle: false,
                  color: scheme.primaryContainer,
                  child: Image.asset(
                    'assets/brand/logo.png',
                    width: 60,
                    height: 60,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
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
                    color: scheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    f,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: scheme.onPrimaryContainer,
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

/// Paso 9: copia cifrada desde el teléfono o el computador, y sin internet.
class BackupArt extends StatelessWidget {
  const BackupArt({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final finance = FinanceColors.of(context);
    return StepArt(
      label:
          'Teléfono y computador con una copia de seguridad protegida, '
          'y un aviso de sin conexión',
      child: _Scaled(
        width: 280,
        height: 170,
        child: Stack(
          children: [
            const Positioned(left: 0, top: 4, child: Sparks(size: 28)),
            Positioned(
              left: 36,
              top: 0,
              child: Stack(
                alignment: const Alignment(0, 0.25),
                children: [
                  Icon(Icons.cloud, size: 96, color: scheme.primary),
                  Icon(Icons.lock, size: 30, color: scheme.onPrimary),
                ],
              ),
            ),
            Positioned(
              left: 10,
              bottom: 0,
              child: Icon(
                Icons.laptop_chromebook,
                size: 92,
                color: scheme.inverseSurface,
              ),
            ),
            Positioned(
              left: 100,
              bottom: 2,
              child: Icon(
                Icons.smartphone,
                size: 64,
                color: scheme.inverseSurface,
              ),
            ),
            Positioned(
              right: 6,
              top: 34,
              child: Badge3d(
                size: 84,
                child: Icon(
                  Icons.wifi_off_rounded,
                  size: 46,
                  color: finance.expense,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Paso 10: escudo con candado.
class SecurityArt extends StatelessWidget {
  const SecurityArt({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final finance = FinanceColors.of(context);
    return StepArt(
      label: 'Escudo con candado',
      child: _Scaled(
        width: 260,
        height: 190,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Positioned(
              bottom: 0,
              child: Container(
                width: 230,
                height: 120,
                decoration: BoxDecoration(
                  color: scheme.primaryContainer,
                  borderRadius: BorderRadius.circular(60),
                ),
              ),
            ),
            const Positioned(left: 6, top: 6, child: Sparks()),
            const Positioned(right: 6, top: 6, child: Sparks(mirror: true)),
            ShaderMask(
              blendMode: BlendMode.srcIn,
              shaderCallback: (bounds) => LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [finance.heroEnd, finance.heroStart],
              ).createShader(bounds),
              child: const Icon(Icons.shield, size: 170),
            ),
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Icon(Icons.lock, size: 58, color: finance.onHero),
            ),
          ],
        ),
      ),
    );
  }
}

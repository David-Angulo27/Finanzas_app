import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_shapes.dart';
import '../../app/theme/look_palette.dart';
import '../../app/theme/palette.dart';
import '../../domain/accounts/account.dart';
import '../../domain/institutions/account_look.dart';
import '../../domain/institutions/institution.dart';
import 'entity_avatar.dart';

/// Una tarjeta sobre su color (D63): de crédito o, en la pantalla de una
/// cuenta, débito (D90). La franquicia va solo como texto: sin logos ni
/// símbolos de pago.
class CreditCardFace extends StatelessWidget {
  const CreditCardFace({
    required this.name,
    required this.look,
    required this.color,
    this.amount,
    this.detail = '',
    this.onTap,
    this.onLongPress,
    this.kindLabel = 'Crédito',
    super.key,
  });

  final String name;
  final AccountLook look;
  final LookColor color;

  /// La deuda. Hereda el color del texto de la tarjeta.
  final Widget? amount;

  /// "Pagar $X al 15 dic".
  final String detail;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  /// "Crédito" o "Débito".
  final String kindLabel;

  static const _radius = BorderRadius.all(Radius.circular(AppRadii.card));

  @override
  Widget build(BuildContext context) {
    final style = LookPalette.of(color);
    final text = Theme.of(context).textTheme
        .apply(bodyColor: style.on, displayColor: style.on);
    final network = switch (look.network) {
      null || CardNetwork.other => null,
      // Sin repetir el nombre: "Visa" de Visa.
      final n => n.label == name ? null : n.label,
    };
    return DecoratedBox(
      decoration: lookDecoration(context, color, radius: _radius),
      child: CustomPaint(
        painter: _ArcPainter(style.on),
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            borderRadius: _radius,
            onTap: onTap,
            onLongPress: onLongPress,
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      EntityAvatar(
                        kind: AccountKind.creditCard,
                        look: look,
                        color: color,
                        ring: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              name,
                              style: text.titleMedium,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            Text(kindLabel, style: text.bodySmall),
                          ],
                        ),
                      ),
                      if (amount != null) ...[
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.45,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerRight,
                            child: DefaultTextStyle.merge(
                              style: text.titleLarge,
                              child: amount!,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 28),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(child: Text(detail, style: text.bodyMedium)),
                      if (network != null) ...[
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                          ),
                          child: Text(
                            network,
                            textAlign: TextAlign.end,
                            style: text.labelMedium?.copyWith(
                              color: style.soft,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Banda diagonal de Hoymoni. Se aleja del color del texto (oscura bajo texto
/// claro y al revés) para no restarle contraste.
class _ArcPainter extends CustomPainter {
  const _ArcPainter(this.on);

  final Color on;

  @override
  void paint(Canvas canvas, Size size) {
    final light = on == AppPalette.white;
    canvas
      ..save()
      ..clipRRect(CreditCardFace._radius.toRRect(Offset.zero & size))
      ..drawCircle(
        Offset(size.width * 0.62, size.height * 2.1),
        math.max(size.width, size.height) * 0.75,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = size.height * 0.7
          ..color = (light ? AppPalette.ink : AppPalette.white).withValues(
            alpha: light ? 0.12 : 0.22,
          ),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.on != on;
}

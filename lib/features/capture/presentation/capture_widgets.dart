import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/capture_colors.dart';
import '../../../domain/capture/capture.dart';

/// Contenedor violeta de la captura automática (D66).
class CaptureContainer extends StatelessWidget {
  const CaptureContainer({required this.child, this.onTap, super.key});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = CaptureColors.of(context);
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.card),
        side: BorderSide(color: colors.border, width: 1.5),
      ),
      child: onTap == null ? child : InkWell(onTap: onTap, child: child),
    );
  }
}

/// Botón principal de la captura.
class CaptureButton extends StatelessWidget {
  const CaptureButton({
    required this.label,
    required this.onPressed,
    this.icon,
    super.key,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = CaptureColors.of(context);
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: colors.accent,
        foregroundColor: colors.onAccent,
      ),
      onPressed: onPressed,
      icon: icon == null ? null : Icon(icon, size: 18),
      label: Text(label),
    );
  }
}

/// Billetera con ondas de pago sin contacto: el ícono propio de la captura y
/// de Google Wallet (nunca su logo).
class ContactlessWalletIcon extends StatelessWidget {
  const ContactlessWalletIcon({this.size = 24, this.color, super.key});

  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            bottom: 0,
            child: Icon(
              Icons.account_balance_wallet_outlined,
              size: size * 0.82,
              color: color,
            ),
          ),
          Positioned(
            right: -size * 0.04,
            top: -size * 0.04,
            child: RotatedBox(
              quarterTurns: 1,
              child: Icon(Icons.wifi, size: size * 0.46, color: color),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Ícono y nombre de la fuente de un movimiento.
class CaptureSourceTag extends StatelessWidget {
  const CaptureSourceTag(this.source, {super.key});

  final CaptureSource source;

  @override
  Widget build(BuildContext context) {
    final color = CaptureColors.of(context).accent;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        switch (source) {
          CaptureSource.googleWallet => ContactlessWalletIcon(
            size: 20,
            color: color,
          ),
          CaptureSource.sms => Icon(Icons.sms_outlined, size: 18, color: color),
          CaptureSource.bankApp => Icon(
            Icons.account_balance_outlined,
            size: 18,
            color: color,
          ),
          CaptureSource.manual => Icon(
            Icons.content_paste,
            size: 18,
            color: color,
          ),
        },
        const SizedBox(width: 6),
        Text(
          source.label,
          style: Theme.of(context).textTheme.labelLarge?.copyWith(color: color),
        ),
      ],
    );
  }
}

/// Pastilla violeta: contador o "Nuevo".
class CaptureBadge extends StatelessWidget {
  const CaptureBadge(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = CaptureColors.of(context);
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: colors.accent,
        shape: const StadiumBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        child: Text(
          text,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: colors.onAccent, fontWeight: FontWeight.w700),
        ),
      ),
    );
  }
}

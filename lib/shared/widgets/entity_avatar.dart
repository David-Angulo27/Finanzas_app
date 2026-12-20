import 'package:material_ui/material_ui.dart';

import '../../app/theme/look_palette.dart';
import '../../domain/accounts/account.dart';
import '../../domain/institutions/account_look.dart';
import '../../domain/institutions/institution.dart';
import '../emojis/hoymoni_emoji.dart';
import 'emoji_view.dart';

/// Círculo de una cuenta o tarjeta (D63): sus iniciales o el dibujo
/// de su tipo (D83), sobre su color. Nunca un logo.
class EntityAvatar extends StatelessWidget {
  EntityAvatar.of(Account account, {super.key})
    : ring = false,
      kind = account.kind,
      look = account.look,
      color = account.color;

  const EntityAvatar({
    required this.kind,
    required this.look,
    required this.color,
    this.ring = false,
    super.key,
  });

  final AccountKind kind;
  final AccountLook look;
  final LookColor color;

  /// Anillo para distinguirlo de un fondo de su mismo color.
  final bool ring;

  static const size = 40.0;
  static const _circle = BorderRadius.all(Radius.circular(size / 2));

  @override
  Widget build(BuildContext context) {
    final on = LookPalette.of(color).on;
    // El catálogo manda sobre lo guardado, por si cambia en una versión.
    final institution = look.institution;
    final initials = institution == null ? look.initials : institution.initials;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: lookDecoration(context, color, radius: _circle).copyWith(
          border: ring ? Border.all(color: on.withValues(alpha: 0.45)) : null,
        ),
        child: SizedBox.square(
          dimension: size,
          child: Center(
            child: kind == AccountKind.cash || initials == null
                ? MediaQuery.withNoTextScaling(
                    child: DecoratedBox(
                      // Los dibujos tienen sus propios colores: un disco
                      // claro los separa de cualquier color de cuenta.
                      decoration: BoxDecoration(
                        color: on.withValues(alpha: 0.92),
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox.square(
                        dimension: size - 8,
                        child: Center(
                          child: EmojiIcon.drawing(
                            _drawing(institution),
                            size: 23,
                            dark: false,
                          ),
                        ),
                      ),
                    ),
                  )
                : MediaQuery.withNoTextScaling(
                    child: Text(
                      initials,
                      style: Theme.of(context).textTheme.titleSmall
                          ?.copyWith(color: on, fontWeight: FontWeight.w600),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  HoymoniEmoji _drawing(Institution? institution) => switch (kind) {
    AccountKind.cash => HoymoniEmoji.efectivo,
    AccountKind.wallet => HoymoniEmoji.billeteraDigital,
    AccountKind.creditCard when institution == null => HoymoniEmoji.cuotaManejo,
    AccountKind.bankLoan when institution == null => HoymoniEmoji.prestamo,
    _ when institution?.kind == InstitutionKind.wallet =>
      HoymoniEmoji.billeteraDigital,
    _ => HoymoniEmoji.banco,
  };
}

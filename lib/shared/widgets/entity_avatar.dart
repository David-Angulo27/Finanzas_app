import 'package:material_ui/material_ui.dart';

import '../../app/theme/look_palette.dart';
import '../../domain/accounts/account.dart';
import '../../domain/institutions/account_look.dart';
import '../../domain/institutions/institution.dart';

/// Círculo de una cuenta o tarjeta (D63): sus iniciales o el ícono genérico
/// de su tipo, sobre su color. Nunca un logo.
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
                ? Icon(_icon(institution), size: 20, color: on)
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

  IconData _icon(Institution? institution) => switch (kind) {
    AccountKind.cash => Icons.payments_outlined,
    AccountKind.wallet => Icons.account_balance_wallet_outlined,
    AccountKind.creditCard when institution == null => Icons.credit_card,
    AccountKind.bankLoan when institution == null =>
      Icons.request_quote_outlined,
    _ when institution?.kind == InstitutionKind.wallet =>
      Icons.account_balance_wallet_outlined,
    _ => Icons.account_balance_outlined,
  };
}

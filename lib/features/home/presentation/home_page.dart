import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../profile/presentation/avatar_view.dart';

/// Inicio. En la Fase 2 mostrará "Dinero disponible" y "Deuda" por separado,
/// calculados a partir de los movimientos.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).value;
    final name = profile?.displayName;

    return Scaffold(
      appBar: AppBar(
        title: Text(name == null ? 'Hola' : 'Hola, $name'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: AvatarView(
              avatarKey: profile?.avatarKey,
              displayName: name,
              radius: 18,
            ),
          ),
        ],
      ),
      body: const EmptyState(
        icon: Icons.account_balance_wallet_outlined,
        title: 'Aún no tienes cuentas',
        message:
            'Aquí verás tu dinero disponible y tu deuda por separado. '
            'Las cuentas y el efectivo llegan en la Fase 2.',
      ),
    );
  }
}

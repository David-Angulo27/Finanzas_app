import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../domain/profile/setup_progress.dart';
import '../../accounts/presentation/account_editor.dart';

/// "Termina de configurar" (D95): si en el recorrido se omitieron las
/// cuentas. Se va solo en cuanto hay una cuenta, un saldo o un movimiento.
class SetupPendingCard extends ConsumerWidget {
  const SetupPendingCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final balances = ref.watch(accountBalancesProvider).value;
    final movements = ref.watch(transactionsProvider).value;
    // Hasta saber, nada: que no parpadee al abrir.
    if (balances == null || movements == null) return const SizedBox.shrink();
    final cards = ref.watch(cardsProvider).value ?? const [];
    if (cards.isNotEmpty ||
        !SetupProgress.needsAccounts(
          balances: balances,
          movementCount: movements.length,
        )) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Card(
        key: const Key('home-setup-pending'),
        color: scheme.primaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.checklist_rounded,
                    color: scheme.onPrimaryContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Termina de configurar',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Agrega tus cuentas y cuánto tienes hoy en cada una para ver '
                'todo tu dinero en un solo lugar.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onPrimaryContainer,
                ),
              ),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  key: const Key('home-setup-add-account'),
                  onPressed: () => unawaited(showAccountEditor(context)),
                  child: const Text('Agregar una cuenta'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
